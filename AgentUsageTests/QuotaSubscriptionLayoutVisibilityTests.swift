import Foundation
import XCTest

@MainActor
final class QuotaSubscriptionLayoutVisibilityTests: XCTestCase {
    func testHideDuringCheckRejectsLateResultAndShowRequestsFreshReading() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let kimi = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "kimi"
        )
        XCTAssertTrue(fixture.quota.restore(kimi))
        let token = try QuotaLayoutTestSupport.token(kimi)
        XCTAssertTrue(fixture.quota.setEnabled(true, id: kimi.id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let oldGeneration = try XCTUnwrap(fixture.quota.connections[kimi.id]).generation
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(false, token: token))
        let hidden = try XCTUnwrap(fixture.quota.connections[kimi.id])
        XCTAssertNotEqual(hidden.generation, oldGeneration)
        XCTAssertFalse(hidden.isVisible)
        XCTAssertTrue(hidden.isEnabled)
        XCTAssertNil(hidden.plan)
        XCTAssertTrue(hidden.windows.isEmpty)
        XCTAssertFalse(fixture.quota.isRefreshing)
        XCTAssertFalse(fixture.quota.refresh())
        fixture.quota.didWake()
        let callsWhileHidden = await fixture.gate.calls.count
        XCTAssertEqual(callsWhileHidden, 1)
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(true, token: token))
        let old = try QuotaLayoutTestSupport.singleReading(
            kimi,
            plan: "Old fixture plan",
            name: "Monthly",
            used: 90,
            now: fixture.context.now
        )
        await fixture.gate.complete(kimi.id, result: .success(old))
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        let afterLate = try XCTUnwrap(fixture.quota.connections[kimi.id])
        XCTAssertNil(afterLate.plan)
        XCTAssertTrue(afterLate.windows.isEmpty)
        let fresh = try QuotaLayoutTestSupport.singleReading(
            kimi,
            plan: "Renewed",
            name: "Monthly",
            used: 5,
            now: fixture.context.now
        )
        await fixture.gate.complete(kimi.id, result: .success(fresh))
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[kimi.id]?.plan, "Renewed")
    }

    func testShowWithoutAccessKeepsBlockRequiredAndStartsNoRead() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let kimi = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "kimi"
        )
        XCTAssertTrue(fixture.quota.restore(kimi))
        let token = try QuotaLayoutTestSupport.token(kimi)
        XCTAssertTrue(fixture.quota.setEnabled(true, id: kimi.id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(false, token: token))
        XCTAssertTrue(fixture.quota.setEnabled(false, id: kimi.id))
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(true, token: token))
        let state = try XCTUnwrap(fixture.quota.connections[kimi.id])
        XCTAssertTrue(state.isVisible)
        XCTAssertFalse(state.isEnabled)
        let calls = await fixture.gate.calls.count
        XCTAssertEqual(calls, 1)
        let provider = try XCTUnwrap(
            fixture.quota.providers.first { $0.subscriptionID == token }
        )
        XCTAssertFalse(provider.checksEnabled)
        XCTAssertEqual(provider.status, "Limit checks off")
        XCTAssertTrue(provider.windows.isEmpty)
    }

    func testHiddenEntryDoesNotBlockVisiblePeerAndVanishedMoveIsIgnored() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let scenario = try await QuotaLayoutScenario.install(fixture)
        let quota = fixture.quota
        XCTAssertTrue(quota.setSubscriptionVisible(false, token: scenario.kimiToken))
        XCTAssertTrue(quota.refresh())
        try await fixture.gate.wait(for: 3, deadline: fixture.context.deadline)
        let calls = await fixture.gate.calls
        XCTAssertEqual(calls.last?.id, scenario.command.id)
        let fresh = try QuotaLayoutTestSupport.goatReading(
            scenario.command,
            now: fixture.context.now
        )
        await fixture.gate.complete(scenario.command.id, result: .success(fresh))
        try await fixture.settle()
        XCTAssertNil(quota.connections[scenario.kimi.id]?.plan)
        XCTAssertTrue(quota.setSubscriptionVisible(false, token: scenario.commandToken))
        XCTAssertFalse(quota.moveSubscription(scenario.commandToken, .insertion(0)))
        XCTAssertTrue(quota.allSubscriptionsHidden)
        XCTAssertFalse(quota.refresh())
        quota.didWake()
        let hiddenCalls = await fixture.gate.calls.count
        XCTAssertEqual(hiddenCalls, 3)
    }
}
