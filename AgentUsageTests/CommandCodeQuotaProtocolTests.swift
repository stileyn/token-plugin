import Foundation
import XCTest

final class CommandCodeQuotaProtocolTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testRollingCapsAreIndependentAndMonthlyDoesNotUseUnverifiedArithmetic() throws {
        let reading = try self.reading(self.credits(used: 2), subscription: self.subscription())
        XCTAssertEqual(reading.plan, "GOAT")
        XCTAssertEqual(reading.windows.map(\.name), ["Session (5h)", "Weekly", "Monthly"])
        XCTAssertEqual(reading.windows.map(\.usedPercent), [20, 40, nil])
        XCTAssertTrue(reading.windows.allSatisfy { !$0.isBlocked && !$0.resetRule.isEmpty })
        XCTAssertNotNil(reading.windows.last?.resetAt)
        XCTAssertFalse(reading.isComplete)
        let altered = try self.reading(
            self.json([
                "windowLimits": ["limited": true, "fiveHour": ["used": 2, "cap": 10]],
                "credits": [
                    "monthlyCredits": 30, "monthlyCreditsGranted": 40, "purchasedCredits": 1_000,
                ],
                "totalMonthlyCredits": 10,
            ]),
            subscription: self.subscription()
        )
        XCTAssertNil(altered.windows.last?.usedPercent)
    }

    func testUnknownMonthlyTimingRetainsThreeResetRulesWithoutInventingStart() throws {
        let plan = try self.json(["data": ["planId": "individual-goat", "status": "active"]])
        let reading = try self.reading(self.credits(used: 0), subscription: plan)
        XCTAssertEqual(reading.windows.count, 3)
        XCTAssertTrue(reading.windows.allSatisfy { $0.resetAt == nil && !$0.resetRule.isEmpty })
        XCTAssertEqual(reading.windows.map(\.usedPercent), [0, 40, nil])
    }

    func testCreditOnlyAndIneligiblePlansDoNotInheritGOATOrRollingCaps() throws {
        let credits = try self.json([
            "windowLimits": ["limited": false], "credits": ["purchasedCredits": 500],
        ])
        let noPlan = try self.reading(credits, subscription: self.json(["data": NSNull()]))
        XCTAssertTrue(noPlan.windows.isEmpty)
        XCTAssertNil(noPlan.plan)
        XCTAssertFalse(noPlan.isComplete)
        for plan in ["individual-go", "unknown-plan"] {
            let result = try self.reading(
                credits,
                subscription: self.json(["data": ["planId": plan, "status": "active"]])
            )
            XCTAssertEqual(
                result.plan,
                plan == "individual-go" ? "Command Code Go · Provider API unavailable" : nil
            )
            XCTAssertTrue(result.windows.isEmpty)
        }
        let overdue = try self.reading(
            credits,
            subscription: self.json(["data": ["planId": "individual-goat", "status": "past_due"]])
        )
        XCTAssertEqual(overdue.plan, "Payment overdue")
        XCTAssertTrue(overdue.windows.isEmpty)
    }

    func testFreshCreditsAfterFailedSubscriptionCannotRestoreOldPlanOrDate() throws {
        let identity = try self.identity()
        var state = QuotaConnectionState(
            connection: QuotaConnection(
                id: UUID(),
                name: "Command Code",
                disclosure: "Synthetic only",
                fallback: "Studio",
                expectedIdentity: identity,
                verifiedIdentity: identity,
                clientBinding: nil
            ),
            isEnabled: true
        )
        try state.accept(
            self.reading(self.credits(used: 2), subscription: self.subscription()),
            startedAt: self.now,
            now: self.now,
            policy: .standard
        )
        XCTAssertEqual(state.plan, "GOAT")
        XCTAssertNotNil(state.windows.last?.resetAt)
        try state.accept(
            self.reading(self.credits(used: 3), subscription: nil),
            startedAt: self.now,
            now: self.now,
            policy: .standard
        )
        XCTAssertNil(state.plan)
        XCTAssertEqual(state.windows.first?.usedPercent, 30)
        XCTAssertNil(state.windows.last?.resetAt)
        XCTAssertNil(state.windows.last?.usedPercent)
        XCTAssertEqual(state.status, .partial)
    }

    func testMalformedMissingZeroAndOverageRemainDistinct() throws {
        let missing = try self.reading(
            self.json(["windowLimits": ["limited": true, "fiveHour": ["cap": 10]]]),
            subscription: nil
        )
        XCTAssertNil(missing.windows.first?.usedPercent)
        let zero = try self.reading(self.credits(used: 0), subscription: nil)
        XCTAssertEqual(zero.windows.first?.usedPercent, 0)
        let over = try self.reading(self.credits(used: 11), subscription: nil)
        XCTAssertEqual(try XCTUnwrap(over.windows.first?.usedPercent), 110, accuracy: 1e-6)
        XCTAssertFalse(over.windows.first?.isBlocked ?? true)
        for value in [true, -1, "2"] as [Any] {
            let malformed = try self.reading(
                self.credits(used: value),
                subscription: self.subscription()
            )
            XCTAssertNil(malformed.windows.first?.usedPercent)
            XCTAssertEqual(malformed.windows[1].usedPercent, 40)
            XCTAssertNotNil(malformed.windows.last?.resetAt)
        }
        let invalidCap = try self.reading(
            self.json([
                "windowLimits": [
                    "limited": true, "fiveHour": ["used": 2, "cap": 0],
                    "weekly": ["used": 4, "cap": 10],
                ]
            ]),
            subscription: self.subscription()
        )
        XCTAssertNil(invalidCap.windows.first?.usedPercent)
        XCTAssertEqual(invalidCap.windows[1].usedPercent, 40)
    }

    func testFailedEmptyAndFutureSubscriptionNeverGrantPlanOrErasePending() throws {
        for subscription in [
            try self.json([:]),
            try self.json([
                "success": false, "data": ["planId": "individual-goat", "status": "active"],
            ]),
            try self.json(["data": ["planId": "individual-goat", "status": true]]),
            try self.json([
                "data": [
                    "planId": "individual-goat", "status": "active",
                    "currentPeriodStart": "2028-01-01T00:00:00Z",
                    "currentPeriodEnd": "2028-02-01T00:00:00Z",
                ]
            ]),
        ] {
            let reading = try self.reading(self.credits(used: 2), subscription: subscription)
            XCTAssertNil(reading.plan)
            XCTAssertNil(reading.windows.last?.resetAt)
            XCTAssertFalse(reading.isComplete)
        }
        let omitted = try self.reading(
            self.json(["windowLimits": ["limited": true, "weekly": ["used": 4, "cap": 10]]]),
            subscription: self.subscription()
        )
        XCTAssertEqual(omitted.windows.count, 3)
        XCTAssertNil(omitted.windows.first?.usedPercent)
        XCTAssertNotNil(omitted.windows.last?.resetAt)
        let empty = try self.reading(
            self.json(["windowLimits": ["limited": true]]),
            subscription: self.json([:])
        )
        XCTAssertFalse(empty.isComplete)
    }

    func testCommandEpochNumbersAndStringsHaveOneSupportedInterpretation() throws {
        for value in [1_800_003_600, 1_800_003_600_000, "1800003600", "1800003600000"] as [Any] {
            let reading = try self.reading(
                self.json([
                    "windowLimits": [
                        "limited": true, "fiveHour": ["used": 2, "cap": 10, "resetAt": value],
                        "weekly": ["used": 4, "cap": 10, "resetAt": value],
                    ]
                ]),
                subscription: self.json([
                    "data": [
                        "planId": "individual-goat", "status": "active", "currentPeriodEnd": value,
                    ]
                ])
            )
            XCTAssertEqual(
                reading.windows.compactMap(\.resetAt),
                Array(repeating: self.now.addingTimeInterval(3_600), count: 3)
            )
        }
        for raw in [
            "true", "null", "-1", "999999999", "10000000000", "10000000000000", "\"Infinity\"",
            "{}",
        ] {
            let date = try JSONDecoder().decode(CommandCodeQuotaDate.self, from: Data(raw.utf8))
            XCTAssertNil(date.value, raw)
        }
        let lower = try JSONDecoder().decode(
            CommandCodeQuotaDate.self,
            from: Data("1000000000".utf8)
        )
        XCTAssertEqual(lower.value, Date(timeIntervalSince1970: 1_000_000_000))
    }

    func testFailedCreditsAndUnboundedNestedMetersDoNotSupplyUsage() throws {
        for credits in [
            try self.json([
                "success": false,
                "windowLimits": ["limited": true, "weekly": ["used": 4, "cap": 10]],
            ]),
            try self.json(["windowLimits": ["limited": false, "weekly": ["used": 4, "cap": 10]]]),
        ] {
            let reading = try self.reading(credits, subscription: self.subscription())
            XCTAssertEqual(reading.windows.count, 3)
            XCTAssertTrue(reading.windows.allSatisfy { $0.usedPercent == nil })
            XCTAssertNotNil(reading.windows.last?.resetAt)
        }
        let malformed = try self.reading(
            self.json([
                "windowLimits": [
                    "limited": true, "fiveHour": false, "weekly": ["used": 4, "cap": 10],
                ]
            ]),
            subscription: self.subscription()
        )
        XCTAssertNil(malformed.windows.first?.usedPercent)
        XCTAssertEqual(malformed.windows[1].usedPercent, 40)
        XCTAssertNotNil(malformed.windows.last?.resetAt)
    }

    private func reading(_ credits: Data, subscription: Data?) throws -> QuotaReading {
        try CommandCodeQuotaProtocol.reading(
            credits: credits,
            subscription: subscription,
            identity: self.identity(),
            observedAt: self.now,
            maximumWindows: 8
        )
    }

    private func identity() throws -> QuotaIdentity {
        try CommandCodeQuotaProtocol.account(
            self.json([
                "success": true, "user": ["id": "synthetic-user"], "org": ["id": "synthetic-org"],
            ])
        )
    }

    private func credits(used: Any) throws -> Data {
        try self.json([
            "windowLimits": [
                "limited": true, "fiveHour": ["used": used, "cap": 10],
                "weekly": ["used": 4, "cap": 10],
            ]
        ])
    }

    private func subscription() throws -> Data {
        try self.json([
            "data": [
                "planId": "individual-goat", "status": "active",
                "currentPeriodStart": "2027-01-01T00:00:00Z",
                "currentPeriodEnd": "2027-02-01T00:00:00Z",
            ]
        ])
    }

    private func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }
}
