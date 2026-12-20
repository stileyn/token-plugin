import Foundation
import XCTest

final class CodexQuotaProtocolTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testAccountRequiresOpaqueUserWorkspaceAndFirstPartyRouting() throws {
        let account = try CodexQuotaProtocol.account(self.account("fixture-user", "fixture-space"))
        XCTAssertEqual(account.identity.providerID, "codex")
        XCTAssertEqual(account.identity.accountID, "fixture-user")
        XCTAssertEqual(account.identity.workspaceID, "fixture-space")
        for (user, workspace) in [("", "fixture-space"), ("fixture-user", " ")] {
            XCTAssertThrowsError(try CodexQuotaProtocol.account(self.account(user, workspace)))
        }
        for raw in [
            "{}", "{\"account\":null}",
            "{\"account\":{\"type\":\"apiKey\"},\"userId\":\"fixture-user\"}",
        ] {
            XCTAssertThrowsError(try CodexQuotaProtocol.account(Data(raw.utf8)))
        }
        let custom = try XCTUnwrap(
            String(data: self.account("fixture-user", "fixture-space"), encoding: .utf8)
        )
        .replacingOccurrences(of: "chatgpt.com", with: "example.invalid")
        XCTAssertThrowsError(try CodexQuotaProtocol.account(Data(custom.utf8)))
    }

    func testKeyedBucketsIgnoreLegacyAndNeverInferPerWindowBlock() throws {
        let body = try self.limits(
            [
                "codex": [
                    "limitName": "Codex",
                    "primary": ["usedPercent": 20, "resetsAt": 1_800_000_300],
                    "secondary": ["usedPercent": 40],
                ],
                "spark": ["limitName": "Spark", "secondary": ["usedPercent": 25]],
            ],
            permission: false
        )
        let reading = try self.reading(body)
        XCTAssertEqual(
            reading.windows.map(\.id),
            ["codex/Primary", "codex/Secondary", "spark/Secondary"]
        )
        XCTAssertEqual(reading.windows.map(\.usedPercent), [20, 40, 25])
        XCTAssertEqual(reading.windows.last?.name, "Spark · Secondary")
        XCTAssertEqual(reading.windows.first?.resetAt, self.now.addingTimeInterval(300))
        XCTAssertTrue(reading.windows.allSatisfy { !$0.isBlocked })
        XCTAssertTrue(reading.isComplete)
    }

    func testWeeklyOnlyEmptyAndLegacyPreserveAbsence() throws {
        let weekly = try self.reading(
            self.limits(
                ["codex": ["secondary": ["usedPercent": 0, "windowDurationMins": 10_080]]],
                permission: true
            )
        )
        XCTAssertEqual(weekly.windows.count, 1)
        XCTAssertEqual(weekly.windows.first?.usedPercent, 0)
        XCTAssertNil(weekly.windows.first?.resetAt)
        XCTAssertEqual(weekly.windows.first?.name, "codex · Weekly")
        let emptyMap = try self.reading(self.limits([:], permission: true))
        XCTAssertEqual(emptyMap.windows.map(\.usedPercent), [99])
        XCTAssertFalse(emptyMap.isComplete)
        var legacyObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: self.limits([:], permission: true)) as? [String: Any]
        )
        legacyObject.removeValue(forKey: "rateLimitsByLimitId")
        let legacy = try self.reading(JSONSerialization.data(withJSONObject: legacyObject))
        XCTAssertEqual(legacy.windows.map(\.usedPercent), [99])
        XCTAssertFalse(legacy.isComplete)
    }

    func testMissingProofAndSwitchingWithdrawIdentity() throws {
        for permission in [NSNull(), 1] as [Any] {
            let body = try self.limits([:], permission: permission)
            XCTAssertThrowsError(try self.reading(body)) { error in
                XCTAssertEqual(error as? QuotaFailure, .authenticationRequired)
            }
        }
        let before = try CodexQuotaProtocol.account(self.account("fixture-user", "fixture-space"))
        let other = try CodexQuotaProtocol.account(self.account("other-user", "fixture-space"))
        XCTAssertThrowsError(
            try CodexQuotaProtocol.reading(
                self.limits([:], permission: true),
                before: before,
                after: other,
                observedAt: self.now,
                maximumWindows: 8
            )
        ) { error in XCTAssertEqual(error as? QuotaFailure, .authenticationRequired) }
        let wrongWorkspace = try XCTUnwrap(
            String(data: self.limits([:], permission: true), encoding: .utf8)
        )
        .replacingOccurrences(of: "fixture-space", with: "other-space")
        XCTAssertThrowsError(try self.reading(Data(wrongWorkspace.utf8)))
    }

    func testMalformedWindowAndBoundsCannotBecomeZeroOrTruncatedCredit() throws {
        for value in [-1, 0.1, true, NSNull(), Int64.max] as [Any] {
            let body = try self.limits(
                ["codex": ["primary": ["usedPercent": value]]],
                permission: true
            )
            XCTAssertThrowsError(try self.reading(body)) { error in
                XCTAssertEqual(error as? QuotaFailure, .invalidResponse)
            }
        }
        XCTAssertThrowsError(
            try self.reading(
                self.limits(
                    ["codex": ["primary": ["usedPercent": 10, "resetsAt": 1_800_000_000_000]]],
                    permission: true
                )
            )
        )
        XCTAssertThrowsError(
            try self.reading(self.limits(["codex": ["limitId": "other"]], permission: true))
        )
    }

    func testDurationLabelsDoNotInferWindowTypeFromItsSlot() throws {
        let reading = try self.reading(
            self.limits(
                [
                    "model": [
                        "limitName": "Model allowance",
                        "primary": ["usedPercent": 10, "windowDurationMins": 10_080],
                        "secondary": ["usedPercent": 20, "windowDurationMins": 300],
                    ]
                ],
                permission: true
            )
        )
        XCTAssertEqual(reading.windows.first?.name, "Model allowance · Weekly")
        XCTAssertEqual(reading.windows.last?.name.hasPrefix("Model allowance · Session ("), true)
        for map in [[" ": [:]], ["codex": ["limitId": " "]]] {
            XCTAssertThrowsError(try self.reading(self.limits(map, permission: true)))
        }
    }

    func testLegacyKeepsThePendingKeyedWindowIdentity() throws {
        let account = try CodexQuotaProtocol.account(self.account("fixture-user", "fixture-space"))
        let connection = QuotaConnection(
            id: UUID(),
            name: "Synthetic Codex",
            disclosure: "Synthetic only",
            fallback: "Codex usage",
            expectedIdentity: account.identity,
            verifiedIdentity: account.identity,
            clientBinding: nil
        )
        var state = QuotaConnectionState(connection: connection, isEnabled: true)
        let keyed = try self.reading(
            self.limits(
                ["codex": ["secondary": ["usedPercent": 36, "resetsAt": 1_800_000_010]]],
                permission: true
            )
        )
        try state.accept(keyed, startedAt: self.now, now: self.now, policy: .standard)
        let afterReset = self.now.addingTimeInterval(10)
        state.expire(at: afterReset)
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: self.limits([:], permission: true)) as? [String: Any]
        )
        object["rateLimits"] = ["limitId": "codex", "secondary": ["usedPercent": 36]]
        object.removeValue(forKey: "rateLimitsByLimitId")
        let legacy = try self.reading(JSONSerialization.data(withJSONObject: object))
        try state.accept(legacy, startedAt: self.now, now: afterReset, policy: .standard)
        XCTAssertEqual(state.windows.count, 1)
        XCTAssertEqual(state.windows.first?.id, "codex/Secondary")
        XCTAssertNil(state.windows.first?.usedPercent)
        XCTAssertEqual(state.windows.first?.pendingCutoff, afterReset)
    }

    private func account(_ user: String, _ workspace: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "account": ["type": "chatgpt", "email": "discarded synthetic display value"],
            "userId": user,
            "workspaceRouting": [
                "chatgptAccountId": workspace, "backendOrigin": "https://chatgpt.com",
            ],
        ])
    }

    private func limits(_ map: [String: Any], permission: Any) throws -> Data {
        var object: [String: Any] = [
            "ordinaryUsageAllowed": permission,
            "accountId": "fixture-space",
            "rateLimits": ["primary": ["usedPercent": 99]],
        ]
        object["rateLimitsByLimitId"] = map
        return try JSONSerialization.data(withJSONObject: object)
    }

    private func reading(_ data: Data) throws -> QuotaReading {
        let account = try CodexQuotaProtocol.account(self.account("fixture-user", "fixture-space"))
        return try CodexQuotaProtocol.reading(
            data,
            before: account,
            after: account,
            observedAt: self.now,
            maximumWindows: 8
        )
    }
}
