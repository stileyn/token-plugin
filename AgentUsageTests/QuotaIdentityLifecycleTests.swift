import Foundation
import XCTest

@MainActor
final class QuotaIdentityLifecycleTests: XCTestCase {
    func testHideShowRejectsTheOldGenerationAndRetainsConsent() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        fixture.quota.setEnabled(true, id: id)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let old = try fixture.reading(id, used: 90, plan: "Old fixture plan")
        fixture.quota.setVisible(false, id: id)
        XCTAssertEqual(fixture.quota.connections[id]?.isEnabled, true)
        fixture.quota.setVisible(true, id: id)
        XCTAssertFalse(fixture.quota.isRefreshing)
        await fixture.gate.complete(id, result: .success(old))
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        XCTAssertNil(fixture.quota.connections[id]?.plan)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 5, plan: nil))
        )
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.usedPercent, 5)
    }

    func testSameAccountReconnectHasANewLifetimeAndNoOldPlanFallback() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let oldID = try fixture.connect("first")
        fixture.quota.setEnabled(true, id: oldID)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let old = try fixture.reading(oldID, used: 90, plan: "Old fixture plan")
        let oldConnection = try XCTUnwrap(fixture.quota.connections[oldID]?.connection)
        fixture.quota.disconnect(oldID)
        let nextID = try fixture.connect("first")
        XCTAssertNotEqual(oldID, nextID)
        XCTAssertFalse(fixture.quota.restore(oldConnection))
        XCTAssertEqual(fixture.quota.connections[nextID]?.isEnabled, false)
        fixture.quota.setEnabled(true, id: nextID)
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        await fixture.gate.complete(oldID, result: .success(old))
        await fixture.gate.complete(nextID, result: .failure(.offline))
        try await fixture.settle()
        XCTAssertNil(fixture.quota.connections[oldID])
        XCTAssertNil(fixture.quota.connections[nextID]?.plan)
        XCTAssertEqual(fixture.quota.connections[nextID]?.windows.isEmpty, true)
    }

    func testHideRetainsRetryDeadlineAndWakeAndManualRespectIt() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        fixture.quota.setEnabled(true, id: id)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let retry = fixture.context.now.addingTimeInterval(120)
        await fixture.gate.complete(id, result: .failure(.rateLimited(retryAt: retry)))
        try await fixture.settle()
        fixture.quota.setVisible(false, id: id)
        fixture.quota.setVisible(true, id: id)
        fixture.quota.didWake()
        XCTAssertFalse(fixture.quota.refresh())
        XCTAssertEqual(fixture.quota.connections[id]?.retryAt, retry)
        await fixture.advance(.seconds(119))
        XCTAssertFalse(fixture.quota.refresh())
        await fixture.advance(.seconds(1))
        XCTAssertTrue(fixture.quota.refresh())
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 0, plan: nil))
        )
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.usedPercent, 0)
    }

    func testInitialHiddenConsentNeverDispatchesAndDoesNotBlockVisiblePeer() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let hidden = try QuotaTestFixture.connection("hidden")
        let visible = try QuotaTestFixture.connection("visible")
        let fixture = try QuotaTestFixture(initial: [(hidden, false), (visible, true)])
        defer { fixture.close() }
        let initialCalls = await fixture.gate.calls.count
        XCTAssertEqual(initialCalls, 0)
        XCTAssertEqual(fixture.quota.connections[hidden.id]?.isEnabled, true)
        XCTAssertEqual(fixture.quota.connections[hidden.id]?.isVisible, false)
        XCTAssertTrue(fixture.quota.refresh())
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let calls = await fixture.gate.calls.map(\.id)
        XCTAssertEqual(calls, [visible.id])
        await fixture.gate.complete(
            visible.id,
            result: .success(try fixture.reading(visible.id, used: 25, plan: nil))
        )
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[hidden.id]?.windows.isEmpty, true)
        XCTAssertEqual(fixture.quota.connections[visible.id]?.windows.first?.usedPercent, 25)
    }

    func testVisibleRefreshStopsOnCloseAndReopenChecksFreshness() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.restoreEnabled("first")
        fixture.quota.panelOpened()
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 1, plan: nil))
        )
        try await fixture.settle()
        try await fixture.clock.wait(
            for: QuotaRefreshPolicy.standard.presentationInterval,
            deadline: fixture.context.deadline
        )
        await fixture.advance(QuotaRefreshPolicy.standard.refreshInterval)
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        fixture.quota.panelClosed()
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 2, plan: nil))
        )
        try await fixture.settle()
        await fixture.advance(QuotaRefreshPolicy.standard.refreshInterval)
        let count = await fixture.gate.calls.count
        XCTAssertEqual(count, 2)
        fixture.quota.panelOpened()
        try await fixture.gate.wait(for: 3, deadline: fixture.context.deadline)
        fixture.quota.panelClosed()
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 3, plan: nil))
        )
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.usedPercent, 3)
    }

    func testDisableReenableRejectsOldResultsAndUnchangedConsentCoalesces() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        fixture.quota.setEnabled(true, id: id)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        fixture.quota.setEnabled(true, id: id)
        XCTAssertTrue(fixture.quota.isRefreshing)
        fixture.quota.setEnabled(false, id: id)
        XCTAssertFalse(fixture.quota.refresh())
        fixture.quota.setEnabled(true, id: id)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 90, plan: "Old fixture plan"))
        )
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        XCTAssertNil(fixture.quota.connections[id]?.plan)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 1, plan: nil))
        )
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.usedPercent, 1)
    }
}
