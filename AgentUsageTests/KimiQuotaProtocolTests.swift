import Foundation
import XCTest

final class KimiQuotaProtocolTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testSharedMonthlyPoolIsOneMeterWithCodeShareOnly() throws {
        let reading = try self.reading([
            "limit_5h": ["used_ratio": 0.2],
            "limit_7d": ["used_ratio": "0.4"],
            "limit_month_total": ["used_ratio": 0.25, "reset_time": "2027-02-01T00:00:00Z"],
            "limit_month_code": ["used_ratio": 0.1],
            "future_pool": true,
        ])
        XCTAssertEqual(reading.windows.map(\.usedPercent), [20, 40, 25])
        XCTAssertEqual(reading.windows.map(\.name), ["Session (5h)", "Weekly", "Monthly"])
        XCTAssertEqual(reading.windows.last?.detail, "Code share: 10%")
        XCTAssertTrue(reading.isComplete)
        XCTAssertTrue(reading.windows.allSatisfy { !$0.isBlocked && !$0.resetRule.isEmpty })
        XCTAssertNotNil(reading.windows.last?.resetAt)
    }

    func testMissingAndMalformedUsageNeverBecomeZero() throws {
        for entries: [String: Any] in [
            [:], ["limit_5h": [:]],
            ["limit_5h": ["used_ratio": NSNull()]],
            ["limit_5h": ["used_ratio": 0], "limit_month_total": ["used_ratio": 0]],
            ["limit_5h": ["used_ratio": 0], "limit_7d": ["used_ratio": 0]],
        ] {
            let reading = try self.reading(entries)
            XCTAssertFalse(reading.isComplete)
            if entries.count == 1 { XCTAssertNil(reading.windows.first?.usedPercent) }
        }
        let zero = try self.reading(["limit_5h": ["used_ratio": 0]])
        XCTAssertEqual(zero.windows.first?.usedPercent, 0)
        for value in [true, -1, "NaN", "bad"] as [Any] {
            XCTAssertThrowsError(try self.reading(["limit_5h": ["used_ratio": value]])) { error in
                XCTAssertEqual(error as? QuotaFailure, .invalidResponse)
            }
        }
    }

    func testOmissionsRetainPriorWindowsAndPendingCutoff() throws {
        let account = try self.account("Legacy")
        var state = QuotaConnectionState(
            connection: QuotaConnection(
                id: UUID(),
                name: "Synthetic Kimi",
                disclosure: "Synthetic only",
                fallback: "Console",
                expectedIdentity: account.identity,
                verifiedIdentity: account.identity,
                clientBinding: nil
            ),
            isEnabled: true
        )
        let complete = try self.reading([
            "limit_5h": ["used_ratio": 0.2],
            "limit_7d": ["used_ratio": 0.4, "reset_time": "2027-03-01T08:00:00Z"],
            "limit_month_total": ["used_ratio": 0.25],
        ])
        try state.accept(complete, startedAt: self.now, now: self.now, policy: .standard)
        let cutoff = try XCTUnwrap(state.windows.first { $0.id == "limit_7d" }?.resetAt)
        state.expire(at: cutoff)
        let partial = try self.reading([
            "limit_5h": ["used_ratio": 0.3], "limit_month_total": ["used_ratio": 0.5],
        ])
        try state.accept(partial, startedAt: cutoff, now: cutoff, policy: .standard)
        let weekly = try XCTUnwrap(state.windows.first { $0.id == "limit_7d" })
        XCTAssertEqual(weekly.pendingCutoff, cutoff)
        XCTAssertNil(weekly.usedPercent)
        XCTAssertTrue(weekly.isStale)
        XCTAssertEqual(state.windows.count, 3)
    }

    func testPlanOrIdentityCrossingDoesNotRelabelOldMeters() throws {
        let original = try self.account("Legacy")
        let next = try self.account("New plan")
        XCTAssertThrowsError(
            try KimiQuotaProtocol.reading(
                self.payload(["limit_5h": ["used_ratio": 0.2]]),
                before: original,
                after: next,
                observedAt: self.now,
                maximumWindows: 8
            )
        ) { error in XCTAssertEqual(error as? QuotaFailure, .planChanged) }
        let other = KimiQuotaAccount(
            identity: try QuotaIdentity(
                providerID: "kimi",
                accountID: "other-user",
                workspaceID: nil
            ),
            plan: original.plan
        )
        XCTAssertThrowsError(
            try KimiQuotaProtocol.reading(
                self.payload([:]),
                before: original,
                after: other,
                observedAt: self.now,
                maximumWindows: 8
            )
        ) { error in XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
    }

    func testDatesAreStrictWholeFieldsAndBadTimingPreservesUsage() throws {
        for invalid in [
            "2026-02-31T12:15:40Z", "2026-03-01T04:05:06ZjunkZ", "2026-03-01T04:05:06Z+06:00",
            "2026-03-01T04:05:06+10:99", "2026-03-01T04:05:06+24:00", "2026-03-01T04:05:06",
        ] {
            let reading = try self.reading(["limit_5h": ["used_ratio": 0.2, "reset_time": invalid]])
            XCTAssertNil(reading.windows.first?.resetAt, invalid)
            XCTAssertEqual(reading.windows.first?.usedPercent, 20)
        }
        for invalid in [true, 42, ["wrong": "shape"]] as [Any] {
            let reading = try self.reading([
                "limit_5h": ["used_ratio": 0.2, "reset_time": invalid],
                "limit_7d": ["used_ratio": 0.36],
            ])
            XCTAssertEqual(reading.windows.map(\.usedPercent), [20, 36])
            XCTAssertNil(reading.windows.first?.resetAt)
        }
        XCTAssertEqual(
            QuotaAPIDate.decode("2026-03-01T04:05:06.239+07:00"),
            QuotaAPIDate.decode("2026-02-28T21:05:06.239Z")
        )
        XCTAssertNotNil(QuotaAPIDate.decode("2026-03-01T04:05:06Z"))
    }

    func testProvenPlanChangeDropsOldActiveFiguresWithoutRevokingConsent() throws {
        let account = try self.account("Legacy")
        var state = QuotaConnectionState(
            connection: QuotaConnection(
                id: UUID(),
                name: "Synthetic Kimi",
                disclosure: "Synthetic only",
                fallback: "Console",
                expectedIdentity: account.identity,
                verifiedIdentity: account.identity,
                clientBinding: nil
            ),
            isEnabled: true
        )
        let reading = try self.reading([
            "limit_5h": ["used_ratio": 0.2],
            "limit_7d": ["used_ratio": 0.4, "reset_time": "2027-03-01T08:00:00Z"],
            "limit_month_total": ["used_ratio": 0.25],
        ])
        try state.accept(reading, startedAt: self.now, now: self.now, policy: .standard)
        let cutoff = try XCTUnwrap(state.windows.first { $0.id == "limit_7d" }?.resetAt)
        state.fail(.planChanged, now: cutoff, policy: .standard)
        XCTAssertNil(state.plan)
        XCTAssertEqual(state.windows.map(\.id), ["limit_7d"])
        XCTAssertNil(state.windows.first?.usedPercent)
        XCTAssertEqual(state.windows.first?.pendingCutoff, cutoff)
        XCTAssertTrue(state.isEnabled)
        XCTAssertTrue(state.canEnable)
        XCTAssertNotNil(state.retryAt)
        let fresh = KimiQuotaAccount(identity: account.identity, plan: "New plan")
        let next = try KimiQuotaProtocol.reading(
            self.payload(["limit_5h": ["used_ratio": 0.1]]),
            before: fresh,
            after: fresh,
            observedAt: cutoff,
            maximumWindows: 8
        )
        try state.accept(next, startedAt: cutoff, now: cutoff, policy: .standard)
        XCTAssertEqual(state.plan, "New plan")
        XCTAssertEqual(state.windows.last?.usedPercent, 10)
    }

    private func reading(_ usages: [String: Any]) throws -> QuotaReading {
        let account = try self.account("Legacy")
        return try KimiQuotaProtocol.reading(
            self.payload(usages),
            before: account,
            after: account,
            observedAt: self.now,
            maximumWindows: 8
        )
    }

    private func payload(_ usages: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["usages": usages])
    }

    private func account(_ plan: String) throws -> KimiQuotaAccount {
        KimiQuotaAccount(
            identity: try QuotaIdentity(
                providerID: "kimi",
                accountID: "synthetic-user",
                workspaceID: "personal"
            ),
            plan: plan
        )
    }
}
