import Foundation
import SwiftUI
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

    func testDropGeometryAndEscapeCancelsOnlyAnActiveDrag() {
        let frames = [
            CGRect(x: 0, y: 0, width: 100, height: 20),
            CGRect(x: 0, y: 24, width: 100, height: 20),
        ]
        XCTAssertEqual(SubscriptionDropGeometry.insertionIndex(locationY: 5, frames: frames), 0)
        XCTAssertEqual(SubscriptionDropGeometry.insertionIndex(locationY: 15, frames: frames), 1)
        XCTAssertEqual(SubscriptionDropGeometry.insertionIndex(locationY: 35, frames: frames), 2)
        XCTAssertEqual(SubscriptionDropGeometry.markerY(target: 0, frames: frames), 0)
        XCTAssertEqual(SubscriptionDropGeometry.markerY(target: 1, frames: frames), 22)
        XCTAssertEqual(SubscriptionDropGeometry.markerY(target: 2, frames: frames), 44)
        XCTAssertNil(SubscriptionDropGeometry.markerY(target: 0, frames: []))
        XCTAssertFalse(
            SubscriptionDropGeometry.acceptsDrop(
                source: nil,
                visibleIDs: ["first"],
                hasProviders: true
            )
        )
        XCTAssertFalse(
            SubscriptionDropGeometry.acceptsDrop(
                source: "vanished",
                visibleIDs: ["first"],
                hasProviders: true
            )
        )
        XCTAssertFalse(
            SubscriptionDropGeometry.acceptsDrop(
                source: "first",
                visibleIDs: ["first"],
                hasProviders: false
            )
        )
        XCTAssertTrue(
            SubscriptionDropGeometry.acceptsDrop(
                source: "first",
                visibleIDs: ["first", "second"],
                hasProviders: true
            )
        )
        let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        let generation = model.subscriptionDragGeneration
        model.beginSubscriptionDrag()
        XCTAssertTrue(model.cancelSubscriptionDrag())
        XCTAssertEqual(model.subscriptionDragGeneration, generation + 1)
        XCTAssertFalse(model.cancelSubscriptionDrag())
        model.beginSubscriptionDrag()
        model.endSubscriptionDrag()
        XCTAssertFalse(model.cancelSubscriptionDrag())
        XCTAssertEqual(model.subscriptionDragGeneration, generation + 1)
    }
}
