import Foundation
import XCTest

@MainActor
final class QuotaDashboardIntegrationTests: XCTestCase {
    func testQuotaCanRefreshWhileHistoryIsPendingWithoutChangingLocalTotals() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let database = try SQLiteUsageFixture()
        let local = LocalReadGate()
        let history = fixture.context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, _ in
                try await local.read(from: roots)
            }
        )
        defer {
            fixture.context.removeSources(history, kind: .openCode)
            Task { await local.finish() }
        }
        history.add(database.url, kind: .openCode)
        try await local.wait(for: 1, deadline: fixture.context.deadline)
        let id = try fixture.restoreEnabled("first")
        let model = DashboardModel(history: history, quota: fixture.quota)
        XCTAssertTrue(model.refresh())
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        XCTAssertTrue(history.isRefreshing)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 25, plan: nil))
        )
        try await fixture.settle()
        XCTAssertEqual(model.snapshot.providers.first?.windows.first?.usedPercent, 25)
        XCTAssertEqual(model.snapshot.accountPeriods, .empty)
        XCTAssertTrue(history.isRefreshing)
        model.selectPeriod(.allTime)
        model.selectScope(.allDevices)
        await local.complete(
            1,
            records: [try LocalRecordFixture(id: "local", date: fixture.context.now).record()]
        )
        try await fixture.context.settle(history)
        XCTAssertEqual(model.snapshot.periods.today.tokens, 120)
        XCTAssertEqual(model.selection.period, .allTime)
        XCTAssertEqual(model.selection.scope, .allDevices)
        let count = await fixture.gate.calls.count
        XCTAssertEqual(count, 1)
    }

    func testPendingQuotaDoesNotBlockManualLocalRefresh() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let database = try SQLiteUsageFixture()
        let local = LocalReadGate()
        let history = fixture.context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, _ in
                try await local.read(from: roots)
            }
        )
        defer {
            fixture.context.removeSources(history, kind: .openCode)
            Task { await local.finish() }
        }
        history.add(database.url, kind: .openCode)
        try await local.wait(for: 1, deadline: fixture.context.deadline)
        await local.complete(1, records: [])
        try await fixture.context.settle(history)
        let id = try fixture.connect("first")
        fixture.quota.setEnabled(true, id: id)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let model = DashboardModel(history: history, quota: fixture.quota)
        XCTAssertTrue(model.refresh())
        try await local.wait(for: 2, deadline: fixture.context.deadline)
        await local.complete(
            2,
            records: [try LocalRecordFixture(id: "local", date: fixture.context.now).record()]
        )
        try await fixture.context.settle(history)
        XCTAssertEqual(model.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(fixture.quota.isRefreshing)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 5, plan: nil))
        )
        try await fixture.settle()
        let count = await fixture.gate.calls.count
        XCTAssertEqual(count, 1)
    }

    func testAbsentHistoryAndOffConnectionsDoNotStartQuotaWorkOnNavigationOrWake() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let history = fixture.context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        let model = DashboardModel(history: history, quota: fixture.quota)
        _ = try fixture.connect("first")
        model.panelOpened()
        model.didWake()
        XCTAssertFalse(model.refresh())
        for period in UsagePeriod.allCases {
            model.selectPeriod(period)
            model.selectScope(.allDevices)
            XCTAssertTrue(model.snapshot.periods.allUnavailable)
        }
        model.panelClosed()
        let count = await fixture.gate.calls.count
        XCTAssertEqual(count, 0)
        XCTAssertEqual(model.snapshot.accountPeriods, .empty)
    }
}
