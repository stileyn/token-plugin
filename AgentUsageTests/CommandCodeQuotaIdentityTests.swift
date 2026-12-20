import Foundation
import XCTest

final class CommandCodeQuotaIdentityTests: XCTestCase {
    func testAccountRequiresSuccessfulOpaqueUserAndOrganization() throws {
        let identity = try CommandCodeQuotaProtocol.account(
            Data(
                "{\"success\":true,\"user\":{\"id\":\"synthetic-user\"},\"org\":{\"id\":\"synthetic-org\"}}"
                    .utf8
            )
        )
        XCTAssertEqual(identity.providerID, "commandcode")
        XCTAssertEqual(identity.accountID, "synthetic-user")
        XCTAssertEqual(identity.workspaceID, "synthetic-org")
        for object: [String: Any] in [
            ["success": true, "user": ["id": "synthetic-user"]],
            ["success": false, "user": ["id": "user"], "org": ["id": "org"]],
            ["success": true, "user": ["id": " "], "org": ["id": "org"]],
            ["success": true, "user": ["id": "user"], "org": ["id": " "]],
        ] {
            XCTAssertThrowsError(
                try CommandCodeQuotaProtocol.account(JSONSerialization.data(withJSONObject: object))
            ) { error in
                XCTAssertEqual(error as? QuotaFailure, .authenticationRequired)
            }
        }
    }

    func testNullSubscriptionRetainsOnlyStalePriorFigures() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var state = try self.previousState(at: now)
        let unknown = try CommandCodeQuotaProtocol.reading(
            credits: Data("{\"windowLimits\":{\"limited\":false}}".utf8),
            subscription: Data("{\"data\":null}".utf8),
            identity: try XCTUnwrap(state.connection.expectedIdentity),
            observedAt: now,
            maximumWindows: 8
        )
        try state.accept(unknown, startedAt: now, now: now, policy: .standard)
        XCTAssertFalse(unknown.isComplete)
        XCTAssertNil(state.plan)
        XCTAssertTrue(state.windows.first?.isStale ?? false)
    }

    func testConfirmedGoClearsActiveGOATWithoutRevokingConsent() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var state = try self.previousState(at: now)
        let allowance = try CommandCodeQuotaProtocol.reading(
            credits: Data("{\"windowLimits\":{\"limited\":false}}".utf8),
            subscription: Data(
                "{\"data\":{\"planId\":\"individual-go\",\"status\":\"active\"}}".utf8
            ),
            identity: try XCTUnwrap(state.connection.expectedIdentity),
            observedAt: now,
            maximumWindows: 8
        )
        try state.accept(allowance, startedAt: now, now: now, policy: .standard)
        XCTAssertTrue(allowance.isComplete)
        XCTAssertEqual(state.plan, "Command Code Go · Provider API unavailable")
        XCTAssertTrue(state.windows.isEmpty)
        XCTAssertTrue(state.isEnabled)
    }

    private func previousState(at now: Date) throws -> QuotaConnectionState {
        let identity = try QuotaIdentity(
            providerID: "commandcode",
            accountID: "synthetic-user",
            workspaceID: "synthetic-org"
        )
        let connection = QuotaConnection(
            id: UUID(),
            name: "Command Code",
            disclosure: "Synthetic only",
            fallback: "Studio",
            expectedIdentity: identity,
            verifiedIdentity: identity,
            clientBinding: nil
        )
        let original = QuotaReading(
            identity: identity,
            plan: "GOAT",
            windows: [
                try QuotaReadingWindow(
                    id: "monthly",
                    name: "Monthly",
                    usedPercent: 25,
                    isBlocked: false,
                    resetAt: now.addingTimeInterval(3_600),
                    resetRule: "Billing cycle"
                )
            ],
            observedAt: now,
            isComplete: true
        )
        var state = QuotaConnectionState(connection: connection, isEnabled: true)
        try state.accept(original, startedAt: now, now: now, policy: .standard)
        return state
    }
}
