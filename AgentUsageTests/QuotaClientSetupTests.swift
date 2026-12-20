import Foundation
import XCTest

@MainActor
final class QuotaClientSetupTests: XCTestCase {
    func testExplicitSetupPublishesFirstReadingOnceAndNeverPersistsConsent() async throws {
        let client = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: client.directory) }
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let prepared = try await self.prepare(client, kind: .codex, fixture: fixture)
        XCTAssertTrue(fixture.quota.connections.isEmpty)
        let calls = await fixture.gate.setups
        XCTAssertTrue(calls.isEmpty)
        let id = try await self.install(prepared, client: client, fixture: fixture)
        XCTAssertEqual(fixture.quota.connections[id]?.isEnabled, true)
        XCTAssertEqual(fixture.quota.connections[id]?.windows.count, 2)
        let hint = try XCTUnwrap(fixture.quota.connections[id]?.workspaceHint)
        XCTAssertFalse(hint.contains("fixture-space"))
        let reads = await fixture.gate.calls
        XCTAssertTrue(reads.isEmpty)
        XCTAssertNil(fixture.quota.connect(client.executable, kind: .codex, replacing: nil))
        XCTAssertTrue(
            fixture.context.defaults.persistentDomain(forName: fixture.context.name)?.isEmpty
                ?? true
        )
        XCTAssertTrue(fixture.quota.setEnabled(false, id: id))
        XCTAssertTrue(fixture.quota.setEnabled(true, id: id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        await fixture.gate.complete(id, result: .success(prepared.reading))
        try await fixture.settle()
        XCTAssertTrue(
            fixture.context.defaults.persistentDomain(forName: fixture.context.name)?.isEmpty
                ?? true
        )
        let connection = try XCTUnwrap(fixture.quota.connections[id]?.connection)
        let restored = try QuotaTestFixture(initial: [(connection, true)])
        defer { restored.close() }
        XCTAssertEqual(restored.quota.connections[id]?.isEnabled, false)
        let restoredReads = await restored.gate.calls
        XCTAssertTrue(restoredReads.isEmpty)
    }

    func testFailureCancelAndSuccessfulReplacementPreservePeers() async throws {
        let client = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: client.directory) }
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let prepared = try await self.prepare(client, kind: .codex, fixture: fixture)
        let old = try await self.install(prepared, client: client, fixture: fixture)
        let peer = try fixture.connect("peer")
        let failed = try XCTUnwrap(
            fixture.quota.connect(client.executable, kind: .codex, replacing: old)
        )
        try await fixture.gate.waitForSetup(2, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(1, result: .failure(.offline))
        await failed.value
        XCTAssertEqual(
            fixture.quota.connectionStatus(kind: .codex, executable: client.executable),
            "Offline"
        )
        XCTAssertNil(fixture.quota.connectionStatus(kind: .openCode, executable: client.executable))
        XCTAssertNil(fixture.quota.connectionStatus(kind: .codex, executable: client.directory))
        XCTAssertEqual(fixture.quota.connections[old]?.windows.count, 2)
        let cancelled = try XCTUnwrap(
            fixture.quota.connect(client.executable, kind: .codex, replacing: old)
        )
        try await fixture.gate.waitForSetup(3, deadline: fixture.context.deadline)
        fixture.quota.cancelConnection()
        await fixture.gate.completeSetup(2, result: .success(prepared))
        await cancelled.value
        XCTAssertEqual(fixture.quota.connections[old]?.isEnabled, true)
        let replacement = try XCTUnwrap(
            fixture.quota.connect(client.executable, kind: .codex, replacing: old)
        )
        try await fixture.gate.waitForSetup(4, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(3, result: .success(prepared))
        await replacement.value
        XCTAssertNil(fixture.quota.connectionStatus(kind: .codex, executable: client.executable))
        XCTAssertNil(fixture.quota.connections[old])
        XCTAssertNotNil(fixture.quota.connections[peer])
        XCTAssertEqual(fixture.quota.connections.count, 2)
        let fresh = try XCTUnwrap(fixture.quota.connections.values.first { $0.id != peer })
        XCTAssertNotEqual(fresh.id, old)
        XCTAssertEqual(fresh.windows.count, 2)
    }

    func testTargetDisableHideAndDisconnectDefeatLatePreparation() async throws {
        let client = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: client.directory) }
        for action in ["disable", "hide", "disconnect"] {
            let fixture = try QuotaTestFixture()
            defer { fixture.close() }
            let prepared = try await self.prepare(client, kind: .codex, fixture: fixture)
            let old = try await self.install(prepared, client: client, fixture: fixture)
            let replacement = try XCTUnwrap(
                fixture.quota.connect(client.executable, kind: .codex, replacing: old)
            )
            try await fixture.gate.waitForSetup(2, deadline: fixture.context.deadline)
            switch action {
            case "disable":
                _ = fixture.quota.setEnabled(false, id: old)

            case "hide":
                fixture.quota.setVisible(false, id: old)

            default:
                fixture.quota.disconnect(old)
            }
            await fixture.gate.completeSetup(1, result: .success(prepared))
            await replacement.value
            XCTAssertFalse(fixture.quota.isConnecting)
            XCTAssertTrue(fixture.quota.connections.keys.allSatisfy { $0 == old })
            XCTAssertEqual(fixture.quota.connections[old]?.windows.count ?? 0, 0)
        }
    }

    func testNewerSetupAndRevocationCannotResurrectOldLifetime() async throws {
        let client = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: client.directory) }
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let prepared = try await self.prepare(client, kind: .codex, fixture: fixture)
        let first = try XCTUnwrap(
            fixture.quota.connect(client.executable, kind: .codex, replacing: nil)
        )
        try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
        let latest = try XCTUnwrap(
            fixture.quota.connect(client.executable, kind: .codex, replacing: nil)
        )
        try await fixture.gate.waitForSetup(2, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(0, result: .success(prepared))
        await first.value
        XCTAssertTrue(fixture.quota.connections.isEmpty)
        await fixture.gate.completeSetup(1, result: .success(prepared))
        await latest.value
        let old = try XCTUnwrap(fixture.quota.connections.keys.first)
        let replacement = try XCTUnwrap(
            fixture.quota.connect(client.executable, kind: .codex, replacing: old)
        )
        try await fixture.gate.waitForSetup(3, deadline: fixture.context.deadline)
        XCTAssertTrue(fixture.quota.refresh(old))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        await fixture.gate.complete(old, result: .failure(.authenticationRequired))
        try await fixture.settle()
        await fixture.gate.completeSetup(2, result: .success(prepared))
        await replacement.value
        XCTAssertEqual(fixture.quota.connections.count, 1)
        XCTAssertEqual(fixture.quota.connections[old]?.requiresVerification, true)
        XCTAssertEqual(fixture.quota.connections[old]?.isEnabled, false)
        XCTAssertEqual(fixture.quota.connections[old]?.windows.count, 0)
        XCTAssertNil(fixture.quota.connections[old]?.workspaceHint)
        XCTAssertFalse(fixture.quota.setEnabled(true, id: old))
    }

    func testCodexAndGoCoexistWithConsistentEmptyPresentation() async throws {
        let client = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: client.directory) }
        let allowance = try QuotaCLITestContext("synthetic-opencode-no-allowance")
        defer { try? FileManager.default.removeItem(at: allowance.directory) }
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let codex = try await self.prepare(client, kind: .codex, fixture: fixture)
        let codexID = try await self.install(codex, client: client, fixture: fixture)
        let emptyGo = try await self.prepare(allowance, kind: .openCode, fixture: fixture)
        let goID = try await self.install(emptyGo, client: allowance, fixture: fixture)
        XCTAssertEqual(fixture.quota.connections.count, 2)
        XCTAssertEqual(fixture.quota.connections[codexID]?.windows.count, 2)
        XCTAssertEqual(fixture.quota.connections[goID]?.connection.name, "OpenCode")
        XCTAssertEqual(fixture.quota.connections[goID]?.statusText, "No Go allowance reported")
        XCTAssertTrue(
            fixture.quota.providers.first { $0.id == goID.uuidString }?.status?.hasPrefix(
                "No Go allowance reported"
            ) ?? false
        )
        let reading = QuotaReading(
            identity: codex.reading.identity,
            plan: nil,
            windows: [],
            observedAt: fixture.context.now,
            isComplete: true
        )
        let emptyCodex = QuotaCLIPrepared(binding: codex.binding, reading: reading)
        let state = try QuotaConnectionState(
            prepared: emptyCodex,
            startedAt: fixture.context.now,
            now: fixture.context.now,
            policy: .standard
        )
        XCTAssertEqual(state.statusText, "Limits unavailable")
        fixture.quota.disconnect(codexID)
        XCTAssertNil(fixture.quota.connectionStatus(kind: .codex, executable: client.executable))
        XCTAssertEqual(fixture.quota.connections[goID]?.isEnabled, true)
    }

    func testTeardownCancelsPendingPreparationWithoutRetainingOwner() async throws {
        let client = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: client.directory) }
        var fixture: QuotaTestFixture? = try QuotaTestFixture()
        let gate = try XCTUnwrap(fixture?.gate)
        let context = try XCTUnwrap(fixture?.context)
        let clock = try XCTUnwrap(fixture?.clock)
        defer {
            context.clean()
            Task {
                await gate.finish()
                await clock.finish()
            }
        }
        let instant = context.now
        let reader = QuotaCLIReader(policy: .standard, processPolicy: .standard) { instant }
        let prepared = try await reader.prepare(client.executable, kind: .codex)
        weak let owner = fixture?.quota
        let task = try XCTUnwrap(
            fixture?.quota.connect(client.executable, kind: .codex, replacing: nil)
        )
        try await gate.waitForSetup(1, deadline: context.deadline)
        fixture = nil
        XCTAssertNil(owner)
        XCTAssertTrue(task.isCancelled)
        await gate.completeSetup(0, result: .success(prepared))
        await task.value
        let reads = await gate.calls
        XCTAssertTrue(reads.isEmpty)
    }

    private func prepare(
        _ client: QuotaCLITestContext,
        kind: QuotaClientKind,
        fixture: QuotaTestFixture
    ) async throws -> QuotaCLIPrepared {
        let instant = fixture.context.now
        let reader = QuotaCLIReader(policy: .standard, processPolicy: .standard) { instant }
        return try await reader.prepare(client.executable, kind: kind)
    }

    private func install(
        _ prepared: QuotaCLIPrepared,
        client: QuotaCLITestContext,
        fixture: QuotaTestFixture
    ) async throws -> UUID {
        let count = await fixture.gate.setups.count
        let kind = prepared.binding.kind
        let setup = try XCTUnwrap(
            fixture.quota.connect(client.executable, kind: kind, replacing: nil)
        )
        try await fixture.gate.waitForSetup(count + 1, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(count, result: .success(prepared))
        await setup.value
        return try XCTUnwrap(
            fixture.quota.connections.values.first { $0.connection.clientBinding?.kind == kind }?.id
        )
    }
}
