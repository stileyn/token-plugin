import Foundation
import XCTest

@MainActor
final class QuotaReportWithdrawalTests: XCTestCase {
    func testChangedIdentityWithdrawsBothChoicesAndRejectsLateLimitResult() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("withdrawn")
        XCTAssertTrue(fixture.quota.setEnabled(true, id: id))
        XCTAssertTrue(fixture.quota.setReportsEnabled(true, id: id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let previous = try XCTUnwrap(fixture.quota.connections[id])
        let changedIdentity = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "changed",
            workspaceID: nil
        )
        let changed = QuotaConnection(
            id: id,
            name: previous.connection.name,
            disclosure: previous.connection.disclosure,
            fallback: previous.connection.fallback,
            expectedIdentity: previous.connection.expectedIdentity,
            verifiedIdentity: changedIdentity,
            binding: nil
        )
        XCTAssertFalse(fixture.quota.restore(changed))
        let withdrawn = try XCTUnwrap(fixture.quota.connections[id])
        XCTAssertFalse(withdrawn.isEnabled)
        XCTAssertFalse(withdrawn.isReportsEnabled)
        XCTAssertTrue(withdrawn.requiresVerification)
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        XCTAssertFalse(preferences.enabled(for: changed))
        XCTAssertFalse(preferences.reportsEnabled(for: changed))
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 90, plan: "Old fixture plan"))
        )
        try await fixture.settle()
        XCTAssertNil(fixture.quota.connections[id]?.plan)
        XCTAssertTrue(fixture.quota.connections[id]?.windows.isEmpty ?? false)
        XCTAssertFalse(fixture.quota.setEnabled(true, id: id))
        XCTAssertFalse(fixture.quota.setReportsEnabled(true, id: id))
        XCTAssertFalse(fixture.quota.refresh())
        let calls = await fixture.gate.calls.count
        XCTAssertEqual(calls, 1)
    }

    func testDisconnectRemovesBothStoredChoices() throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let connection = try QuotaTestFixture.connection("disconnect")
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        try preferences.save(true, for: connection)
        try preferences.saveReports(true, for: connection)
        XCTAssertTrue(fixture.quota.restore(connection))
        fixture.quota.disconnect(connection.id)
        XCTAssertNil(fixture.quota.connections[connection.id])
        XCTAssertFalse(preferences.enabled(for: connection))
        XCTAssertFalse(preferences.reportsEnabled(for: connection))
        let stored =
            fixture.context.defaults.persistentDomain(forName: fixture.context.name) ?? [:]
        XCTAssertFalse(stored.keys.contains { $0.hasPrefix("quota.limits.") })
        XCTAssertFalse(stored.keys.contains { $0.hasPrefix("quota.reports.") })
    }

    func testUnverifiedConnectionRejectsReportConsentWithoutStateMutation() throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let identity = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "pending-verification",
            workspaceID: nil
        )
        let connection = QuotaConnection(
            id: UUID(),
            name: "Synthetic",
            disclosure: "Synthetic only",
            fallback: "Provider usage",
            expectedIdentity: identity,
            verifiedIdentity: nil,
            binding: nil
        )
        XCTAssertTrue(fixture.quota.restore(connection))
        let state = try XCTUnwrap(fixture.quota.connections[connection.id])
        XCTAssertFalse(state.canEnable)
        XCTAssertFalse(state.isReportsEnabled)
        XCTAssertFalse(fixture.quota.setReportsEnabled(true, id: connection.id))
        XCTAssertFalse(fixture.quota.connections[connection.id]?.isReportsEnabled ?? true)
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        XCTAssertFalse(preferences.reportsEnabled(for: connection))
        XCTAssertThrowsError(try preferences.saveReports(true, for: connection)) { error in
            XCTAssertEqual(error as? QuotaFailure, .authenticationRequired)
        }
        XCTAssertFalse(fixture.quota.connections[connection.id]?.isReportsEnabled ?? true)
    }

    func testAuthenticationFailureWithdrawsBothChoices() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("authentication")
        XCTAssertTrue(fixture.quota.setEnabled(true, id: id))
        XCTAssertTrue(fixture.quota.setReportsEnabled(true, id: id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        await fixture.gate.complete(id, result: .failure(.authenticationRequired))
        try await fixture.settle()
        let state = try XCTUnwrap(fixture.quota.connections[id])
        XCTAssertFalse(state.isEnabled)
        XCTAssertFalse(state.isReportsEnabled)
        XCTAssertFalse(state.canEnable)
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        XCTAssertFalse(preferences.enabled(for: state.connection))
        XCTAssertFalse(preferences.reportsEnabled(for: state.connection))
        XCTAssertFalse(fixture.quota.refresh())
    }
}
