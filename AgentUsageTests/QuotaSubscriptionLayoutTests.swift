import Foundation
import XCTest

@MainActor
final class QuotaSubscriptionLayoutTests: XCTestCase {
    func testDefaultOrderKeepsGoatBlockDistinctFromOpenCodeGo() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let scenario = try await QuotaLayoutScenario.install(fixture)
        let tokens = try QuotaLayoutScenario.fourBlockTokens(fixture)
        let quota = fixture.quota
        XCTAssertEqual(
            quota.providers.map(\.subscriptionID),
            [tokens.codex, tokens.openCode, scenario.kimiToken, scenario.commandToken]
        )
        let command = try XCTUnwrap(
            quota.providers.first { $0.subscriptionID == scenario.commandToken }
        )
        XCTAssertEqual(command.plan, "GOAT")
        XCTAssertEqual(command.windows.map(\.name), ["Session (5h)", "Weekly", "Monthly"])
        let openCode = try XCTUnwrap(
            quota.providers.first { $0.subscriptionID == tokens.openCode }
        )
        XCTAssertEqual(openCode.name, "OpenCode")
        XCTAssertNotEqual(openCode.subscriptionID, command.subscriptionID)
        XCTAssertEqual(quota.connections.count, 4)
        XCTAssertEqual(
            quota.subscriptionLayout.order,
            [
                tokens.codex,
                tokens.openCode,
                scenario.kimiToken,
                scenario.commandToken,
            ]
        )
    }

    func testMovePreservesHiddenSlotAndShowRestoresRenewedBlock() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let scenario = try await QuotaLayoutScenario.install(fixture)
        let tokens = try QuotaLayoutScenario.fourBlockTokens(fixture)
        let quota = fixture.quota
        XCTAssertTrue(quota.setSubscriptionVisible(false, token: scenario.kimiToken))
        XCTAssertEqual(
            quota.providers.map(\.subscriptionID),
            [tokens.codex, tokens.openCode, scenario.commandToken]
        )
        let hidden = try XCTUnwrap(quota.connections[scenario.kimi.id])
        XCTAssertFalse(hidden.isVisible)
        XCTAssertNil(hidden.plan)
        let callsAfterHide = await fixture.gate.calls.count
        XCTAssertEqual(callsAfterHide, 2)
        XCTAssertTrue(quota.moveSubscription(scenario.commandToken, .insertion(0)))
        XCTAssertEqual(
            quota.providers.map(\.subscriptionID),
            [scenario.commandToken, tokens.codex, tokens.openCode]
        )
        XCTAssertTrue(quota.setSubscriptionVisible(true, token: scenario.kimiToken))
        try await fixture.gate.wait(for: 3, deadline: fixture.context.deadline)
        let visible = try XCTUnwrap(quota.connections[scenario.kimi.id])
        XCTAssertNil(visible.plan)
        XCTAssertTrue(visible.windows.isEmpty)
        let renewed = try QuotaLayoutTestSupport.singleReading(
            scenario.kimi,
            plan: "Renewed",
            name: "Monthly",
            used: 5,
            now: fixture.context.now
        )
        await fixture.gate.complete(scenario.kimi.id, result: .success(renewed))
        try await fixture.settle()
        XCTAssertEqual(
            quota.providers.map(\.subscriptionID),
            [scenario.commandToken, tokens.codex, scenario.kimiToken, tokens.openCode]
        )
        XCTAssertEqual(quota.providers[2].plan, "Renewed")
        XCTAssertEqual(
            quota.subscriptionLayout.order,
            [
                scenario.commandToken,
                tokens.codex,
                scenario.kimiToken,
                tokens.openCode,
            ]
        )
        XCTAssertFalse(quota.subscriptionLayout.isHidden(scenario.kimiToken))
    }
}
