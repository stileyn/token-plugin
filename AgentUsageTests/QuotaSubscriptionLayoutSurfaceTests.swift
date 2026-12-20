import Foundation
import XCTest

@MainActor
final class QuotaSubscriptionLayoutSurfaceTests: XCTestCase {
    func testAccountLimitsFramesExposeHeaderMenuGripAndGoatRows() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let scenario = try await QuotaLayoutScenario.install(fixture)
        let providers = fixture.quota.providers
        let command = try XCTUnwrap(
            providers.first { $0.subscriptionID == scenario.commandToken }
        )
        let frames = StatisticsTestHarness().frames(
            AccountLimitsView(providers: providers, updated: nil)
        )
        XCTAssertNotNil(frames["quota-provider-\(command.id)"])
        let providerFrame = try XCTUnwrap(frames["quota-provider-\(command.id)"])
        let header = try XCTUnwrap(frames["quota-header-\(command.id)"])
        let menu = try XCTUnwrap(frames["quota-menu-\(command.id)"])
        let grip = try XCTUnwrap(frames["quota-grip-\(command.id)"])
        XCTAssertLessThanOrEqual(header.maxX, menu.minX + 1)
        XCTAssertLessThanOrEqual(menu.maxX, providerFrame.maxX + 1)
        XCTAssertGreaterThanOrEqual(grip.minX, header.minX - 1)
        for window in command.windows {
            XCTAssertNotNil(frames["quota-\(command.id)-\(window.id)"])
        }
    }

    func testAllHiddenRecoveryAndSettingsListHiddenSubscriptions() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let scenario = try await QuotaLayoutScenario.install(fixture)
        let quota = fixture.quota
        XCTAssertTrue(quota.setSubscriptionVisible(false, token: scenario.kimiToken))
        XCTAssertTrue(quota.setSubscriptionVisible(false, token: scenario.commandToken))
        let history = fixture.context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        let model = DashboardModel(history: history, quota: quota)
        XCTAssertTrue(model.snapshot.providers.isEmpty)
        XCTAssertEqual(model.accountLimitsEmptyState, .allHidden)
        var managed = false
        let harness = StatisticsTestHarness()
        let overview = harness.frames(
            AccountLimitsView(
                providers: [],
                updated: nil,
                emptyState: model.accountLimitsEmptyState
            ) { managed = true }
        )
        XCTAssertNotNil(overview["quota-all-hidden"])
        XCTAssertNotNil(overview["quota-manage-subscriptions"])
        XCTAssertFalse(managed)
        let settings = harness.frames(
            QuotaSubscriptionSettingsView(quota: quota),
            width: 340,
            height: 800
        )
        for entry in quota.subscriptionSettingsEntries {
            XCTAssertTrue(entry.isHidden)
            XCTAssertNotNil(settings["subscription-setting-\(entry.id)"])
            XCTAssertNotNil(settings["quota-show-subscription-\(entry.id)"])
        }
        XCTAssertNotNil(settings["subscription-settings"])
    }

    func testHiddenUnlinkedLimitsCardIsExcludedFromAccountStatistics() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let scenario = try await QuotaLayoutScenario.install(fixture)
        let quota = fixture.quota
        let harness = StatisticsTestHarness()
        let before = harness.frames(
            AccountStatisticsBody(usage: .empty, providers: quota.providers, quotaUpdated: nil)
        )
        XCTAssertNotNil(before["quota-only-\(scenario.kimi.id.uuidString)"])
        XCTAssertNotNil(before["quota-only-\(scenario.command.id.uuidString)"])
        XCTAssertTrue(quota.setSubscriptionVisible(false, token: scenario.kimiToken))
        let after = harness.frames(
            AccountStatisticsBody(usage: .empty, providers: quota.providers, quotaUpdated: nil)
        )
        XCTAssertNil(after["quota-only-\(scenario.kimi.id.uuidString)"])
        XCTAssertNotNil(after["quota-only-\(scenario.command.id.uuidString)"])
    }

    func testHiddenClientAndSavedSlotsIndicateShowFirstInSettings() throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let entry = QuotaSavedKey(
            id: key.id,
            kind: .commandCode,
            creation: UUID(),
            cleanupOnly: false
        )
        try preferences.saveKey(entry)
        let savedToken = QuotaSubscriptionID.api(kind: .commandCode, id: entry.id).token
        try preferences.saveSubscriptionLayout(
            QuotaSubscriptionLayoutRecord(
                order: ["client:codex", savedToken],
                hidden: ["client:codex", savedToken]
            )
        )
        let quota = QuotaLayoutTestSupport.restart(fixture, initial: [])
        defer { quota.panelClosed() }
        let harness = StatisticsTestHarness()
        let client = harness.frames(
            QuotaClientSettingsView(quota: quota),
            width: 400,
            height: 1_000
        )
        XCTAssertNotNil(client["quota-client-hidden"])
        let api = harness.frames(
            QuotaAPISettingsView(quota: quota, replacement: .constant(nil)),
            width: 400,
            height: 1_000
        )
        XCTAssertNotNil(api["quota-saved-hidden-\(entry.id)"])
    }

    func testHiddenQuotaBlockLeavesExistingSyntheticLinkedReportsUnchanged() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let scenario = try await QuotaLayoutScenario.install(fixture)
        let usage = SyntheticDashboard.snapshot.accountPeriods.today
        let harness = StatisticsTestHarness()
        let before = harness.frames(
            AccountStatisticsBody(
                usage: usage,
                providers: fixture.quota.providers,
                quotaUpdated: nil
            )
        )
        let reports = before.filter { key, _ in key.hasPrefix("account-report-") }
        XCTAssertFalse(reports.isEmpty)
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(false, token: scenario.kimiToken))
        let after = harness.frames(
            AccountStatisticsBody(
                usage: usage,
                providers: fixture.quota.providers,
                quotaUpdated: nil
            )
        )
        let reportsAfter = after.filter { key, _ in key.hasPrefix("account-report-") }
        XCTAssertEqual(Set(reportsAfter.keys), Set(reports.keys))
        for (key, frame) in reports {
            XCTAssertEqual(reportsAfter[key]?.size, frame.size)
        }
        XCTAssertNil(after["quota-only-\(scenario.kimi.id.uuidString)"])
    }
}
