import Foundation
import XCTest

@MainActor
final class AppQuitLifecycleTests: XCTestCase {
    func testSharedQuitLifecycleOrdersCancellationRobotRemovalAndTermination() {
        var events: [String] = []
        let lifecycle = QuitLifecycle(
            cancelOwnedWork: { events.append("cancel") },
            removeRobot: { events.append("robot") },
            terminate: { events.append("terminate") }
        )
        let dispatcher = MenuBarShortcutDispatcher(
            refresh: { events.append("refresh") },
            settings: { events.append("settings") },
            quit: { lifecycle.perform() }
        )
        dispatcher.perform(nil)
        XCTAssertTrue(events.isEmpty)
        dispatcher.perform(.quit)
        XCTAssertEqual(events, ["cancel", "robot", "terminate"])
    }

    func testShutdownCancelsPendingLocalReadAndKeepsClientFile() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let original = try Data(contentsOf: fixture.url)
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try await gate.read(from: urls)
        }
        let history = context.coordinator(reader: reader)
        defer { Task { await gate.finish() } }
        let record = try LocalRecordFixture(id: "pending-quit", date: context.now).record()
        let pending = try XCTUnwrap(history.add(fixture.url, kind: .openCode))
        try await gate.wait(for: 1, deadline: context.deadline)
        XCTAssertTrue(history.isRefreshing)
        let model = DashboardModel(history: history, quota: nil)
        model.shutdown()
        XCTAssertTrue(pending.isCancelled)
        XCTAssertFalse(history.isRefreshing)
        await gate.complete(1, records: [record])
        await pending.value
        await Task.yield()
        XCTAssertFalse(history.snapshot.periods.today.tokensAvailable)
        XCTAssertEqual(try Data(contentsOf: fixture.url), original)
    }

    func testShutdownCancelsPendingQuotaWorkAndRejectsLateResults() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("quitting")
        XCTAssertTrue(fixture.quota.setEnabled(true, id: id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let old = try fixture.reading(id, used: 90, plan: "Old fixture plan")
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let setup = try XCTUnwrap(
            fixture.quota.connect(
                .api(QuotaAPIBinding(kind: .commandCode, key: key)),
                replacing: nil
            )
        )
        try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
        let history = fixture.context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        let model = DashboardModel(history: history, quota: fixture.quota)
        model.shutdown()
        XCTAssertTrue(setup.isCancelled)
        XCTAssertFalse(fixture.quota.isRefreshing)
        XCTAssertFalse(fixture.quota.setup.isConnecting)
        await fixture.gate.completeSetup(0, result: .failure(.offline))
        await setup.value
        XCTAssertEqual(fixture.quota.connections.count, 1)
        await fixture.gate.complete(id, result: .success(old))
        await Task.yield()
        XCTAssertNil(fixture.quota.connections[id]?.plan)
        XCTAssertTrue(fixture.quota.connections[id]?.windows.isEmpty ?? false)
        XCTAssertFalse(fixture.quota.isRefreshing)
    }
}
