import Foundation
import XCTest

@MainActor
final class QuotaReportHiddenTests: XCTestCase {
    func testHiddenConnectionPreservesBothChoicesAndStartsNoReportWork() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer {
            fixture.quota.panelClosed()
            fixture.close()
        }
        let connection = try QuotaTestFixture.connection("hidden")
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        try preferences.save(true, for: connection)
        try preferences.saveReports(true, for: connection)
        let hidden = QuotaLayoutTestSupport.restart(fixture, initial: [(connection, false)])
        defer { hidden.panelClosed() }
        let initial = try XCTUnwrap(hidden.connections[connection.id])
        await self.verifyPaused(fixture, hidden, initial)
        try await self.verifyResumed(fixture, connection, hidden, initial)
    }

    private func verifyPaused(
        _ fixture: QuotaTestFixture,
        _ hidden: QuotaCoordinator,
        _ initial: QuotaConnectionState
    ) async {
        XCTAssertTrue(initial.isEnabled)
        XCTAssertTrue(initial.isReportsEnabled)
        XCTAssertFalse(initial.isVisible)
        XCTAssertEqual(initial.reportStatusText, "Account reports paused while hidden")
        let initialCalls = await fixture.gate.calls.count
        XCTAssertEqual(initialCalls, 0)
        XCTAssertFalse(hidden.refresh())
        hidden.didWake()
        hidden.panelOpened()
        hidden.panelClosed()
        let pausedCalls = await fixture.gate.calls.count
        XCTAssertEqual(pausedCalls, 0)
        XCTAssertEqual(hidden.providers.count, 0)
        XCTAssertTrue(
            hidden.accountPeriods.today.status.contains("paused for hidden subscriptions")
        )
    }

    private func verifyResumed(
        _ fixture: QuotaTestFixture,
        _ connection: QuotaConnection,
        _ hidden: QuotaCoordinator,
        _ initial: QuotaConnectionState
    ) async throws {
        XCTAssertTrue(hidden.setSubscriptionVisible(true, token: initial.subscriptionID))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        await fixture.gate.complete(
            connection.id,
            result: .success(
                try QuotaLayoutTestSupport.singleReading(
                    connection,
                    plan: "Fresh",
                    name: "Weekly",
                    used: 20,
                    now: fixture.context.now
                )
            )
        )
        try await QuotaLayoutTestSupport.settle(hidden, deadline: fixture.context.deadline)
        let visible = try XCTUnwrap(hidden.connections[connection.id])
        XCTAssertEqual(visible.plan, "Fresh")
        XCTAssertTrue(visible.isEnabled)
        XCTAssertTrue(visible.isReportsEnabled)
        XCTAssertTrue(visible.isVisible)
        let resumedCalls = await fixture.gate.calls.count
        XCTAssertEqual(resumedCalls, 1)
        XCTAssertEqual(hidden.providers.first?.plan, "Fresh")
    }
}
