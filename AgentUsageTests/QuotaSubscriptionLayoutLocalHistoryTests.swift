import Foundation
import XCTest

@MainActor
final class QuotaSubscriptionLayoutLocalHistoryTests: XCTestCase {
    func testLayoutActionsLeaveLocalHistoryRowsTotalsAndPeriodUnchanged() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let local = try SQLiteUsageFixture()
        try local.schema(legacy: false, current: true)
        try local.assistant(id: "command", session: "root", sequence: 0)
        let counting = CountingLocalRead()
        let readLimits = SQLiteUsageFixture.limits
        let reader = LocalHistoryReader(limits: readLimits) { url, limits in
            try await counting.read(url, limits: limits)
        }
        let history = fixture.context.coordinator(reader: reader)
        defer { fixture.context.removeSources(history, kind: .openCode) }
        history.add(local.url, kind: .openCode)
        try await fixture.context.settle(history)
        let model = DashboardModel(history: history, quota: fixture.quota)
        model.selectPeriod(.sevenDays)
        let periodsBefore = model.snapshot.periods
        let localBefore = periodsBefore.sevenDays
        let dataBefore = try Data(contentsOf: local.url)
        let readsBefore = await counting.count
        let kimi = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "kimi-account"
        )
        let command = try QuotaLayoutTestSupport.apiConnection(
            kind: .commandCode,
            account: "command-account"
        )
        XCTAssertTrue(fixture.quota.restore(kimi))
        XCTAssertTrue(fixture.quota.restore(command))
        let kimiToken = try QuotaLayoutTestSupport.token(kimi)
        let commandToken = try QuotaLayoutTestSupport.token(command)
        XCTAssertTrue(fixture.quota.moveSubscription(commandToken, .before(kimiToken)))
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(false, token: kimiToken))
        XCTAssertEqual(model.snapshot.providers.map(\.subscriptionID), [commandToken])
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(true, token: kimiToken))
        XCTAssertEqual(
            model.snapshot.providers.map(\.subscriptionID),
            [commandToken, kimiToken]
        )
        let periodsAfter = model.snapshot.periods
        XCTAssertEqual(periodsAfter, periodsBefore)
        XCTAssertEqual(periodsAfter.sevenDays.rows, localBefore.rows)
        XCTAssertEqual(periodsAfter.sevenDays.tokens, localBefore.tokens)
        XCTAssertEqual(model.selection.period, .sevenDays)
        XCTAssertEqual(try Data(contentsOf: local.url), dataBefore)
        let readsAfter = await counting.count
        XCTAssertEqual(readsAfter, readsBefore)
        XCTAssertFalse(history.isRefreshing)
    }
}
