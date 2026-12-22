import Foundation
import XCTest

@MainActor
final class QuotaReportConsentTests: XCTestCase {
    func testFourLimitAndReportCombinationsRemainIndependentAndDefaultOff() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        for limitsOn in [false, true] {
            for reportsOn in [false, true] {
                try await self.verifyCombination(limitsOn: limitsOn, reportsOn: reportsOn)
            }
        }
    }

    func testTogglingReportsAndDisablingLimitsStayIndependent() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        try await self.verifyInitialToggle()
        try await self.verifyLimitsDisabled()
    }

    private func verifyCombination(limitsOn: Bool, reportsOn: Bool) async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let connection = try self.configure(fixture, limitsOn: limitsOn, reportsOn: reportsOn)
        if limitsOn { try await self.completeFirstRead(fixture, id: connection.id) }
        let state = try XCTUnwrap(fixture.quota.connections[connection.id])
        XCTAssertEqual(state.isEnabled, limitsOn)
        XCTAssertEqual(state.isReportsEnabled, reportsOn)
        XCTAssertEqual(fixture.quota.providers.first?.checksEnabled, limitsOn)
        XCTAssertEqual(
            state.reportStatusText.contains("Account reports on"),
            reportsOn
        )
        let callCount = await fixture.gate.calls.count
        XCTAssertEqual(callCount, limitsOn ? 1 : 0)
        if !limitsOn {
            XCTAssertFalse(fixture.quota.refresh())
            let afterRefresh = await fixture.gate.calls.count
            XCTAssertEqual(afterRefresh, 0)
        }
        if !reportsOn { XCTAssertEqual(fixture.quota.accountPeriods, .empty) }
        if reportsOn {
            let account = fixture.quota.accountPeriods.today
            XCTAssertNil(account.confirmedTokens)
            let connectionState = fixture.quota.connections[connection.id]
            XCTAssertEqual(
                connectionState?.reportStatusText.contains("Account reports on"),
                true
            )
        }
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        XCTAssertEqual(preferences.enabled(for: connection), limitsOn)
        let reportsEnabled = preferences.reportsEnabled(for: connection)
        if reportsOn {
            XCTAssertTrue(reportsEnabled, "Expected reports enabled for \(connection.id)")
        } else {
            XCTAssertFalse(reportsEnabled)
        }
        let model = DashboardModel(
            history: fixture.context.coordinator(
                reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
            ),
            quota: fixture.quota
        )
        XCTAssertEqual(model.snapshot.accountPeriods, fixture.quota.accountPeriods)
        XCTAssertEqual(model.snapshot.providers.first?.checksEnabled, limitsOn)
    }

    private func configure(
        _ fixture: QuotaTestFixture,
        limitsOn: Bool,
        reportsOn: Bool
    ) throws -> QuotaConnection {
        let connection = try QuotaTestFixture.connection("combo")
        XCTAssertTrue(fixture.quota.restore(connection))
        let initial = try XCTUnwrap(fixture.quota.connections[connection.id])
        XCTAssertFalse(initial.isEnabled)
        XCTAssertFalse(initial.isReportsEnabled)
        XCTAssertEqual(initial.statusText, "Limit checks off")
        XCTAssertEqual(initial.reportStatusText, "Account reports off")
        if limitsOn { XCTAssertTrue(fixture.quota.setEnabled(true, id: connection.id)) }
        if reportsOn { XCTAssertTrue(fixture.quota.setReportsEnabled(true, id: connection.id)) }
        return connection
    }

    private func completeFirstRead(_ fixture: QuotaTestFixture, id: UUID) async throws {
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 25, plan: nil))
        )
        try await fixture.settle()
    }

    private func verifyInitialToggle() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("independent")
        XCTAssertTrue(fixture.quota.setEnabled(true, id: id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        XCTAssertTrue(fixture.quota.setReportsEnabled(true, id: id))
        XCTAssertTrue(fixture.quota.setReportsEnabled(false, id: id))
        XCTAssertTrue(fixture.quota.isRefreshing)
        XCTAssertEqual(fixture.quota.connections[id]?.isEnabled, true)
        XCTAssertEqual(fixture.quota.connections[id]?.isReportsEnabled, false)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 25, plan: nil))
        )
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.usedPercent, 25)
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        let connection = try XCTUnwrap(fixture.quota.connections[id]?.connection)
        XCTAssertTrue(preferences.enabled(for: connection))
        XCTAssertFalse(preferences.reportsEnabled(for: connection))
    }

    private func verifyLimitsDisabled() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("preserved-reports")
        XCTAssertTrue(fixture.quota.setReportsEnabled(true, id: id))
        XCTAssertTrue(fixture.quota.setEnabled(true, id: id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        XCTAssertTrue(fixture.quota.setEnabled(false, id: id))
        XCTAssertFalse(fixture.quota.isRefreshing)
        XCTAssertFalse(fixture.quota.connections[id]?.isEnabled ?? true)
        XCTAssertTrue(fixture.quota.connections[id]?.isReportsEnabled ?? false)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 90, plan: "Old fixture plan"))
        )
        try await fixture.settle()
        XCTAssertNil(fixture.quota.connections[id]?.plan)
        XCTAssertTrue(fixture.quota.connections[id]?.windows.isEmpty ?? false)
        _ = fixture.quota.refresh()
        let connection = try XCTUnwrap(fixture.quota.connections[id]?.connection)
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        XCTAssertTrue(preferences.reportsEnabled(for: connection))
        XCTAssertFalse(preferences.enabled(for: connection))
        let connectionState = fixture.quota.connections[id]
        XCTAssertEqual(
            connectionState?.reportStatusText.contains("Account reports on"),
            true
        )
        let callCount = await fixture.gate.calls.count
        XCTAssertEqual(callCount, 1)
    }
}
