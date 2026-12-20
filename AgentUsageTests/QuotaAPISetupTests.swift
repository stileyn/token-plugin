import Foundation
import XCTest

@MainActor
final class QuotaAPISetupTests: XCTestCase {
    func testExplicitSetupPublishesFirstReadingWithoutFetchOrPersistedConsent() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let prepared = try self.prepared(
            kind: .commandCode,
            account: "synthetic-account",
            now: fixture.context.now
        )
        let binding = try XCTUnwrap(prepared.binding.api)
        let task = try XCTUnwrap(fixture.quota.connect(.api(binding), replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
        XCTAssertTrue(fixture.quota.connections.isEmpty)
        await fixture.gate.completeSetup(0, result: .success(prepared))
        await task.value
        let state = try XCTUnwrap(fixture.quota.connections.values.first)
        XCTAssertTrue(state.isEnabled)
        XCTAssertEqual(state.windows.first?.usedPercent, 20)
        let reads = await fixture.gate.calls
        XCTAssertTrue(reads.isEmpty)
        let hint = try XCTUnwrap(state.workspaceHint)
        XCTAssertFalse(hint.contains("synthetic-account"))
        XCTAssertTrue(hint.contains("Account"))
        XCTAssertTrue(
            fixture.context.defaults.persistentDomain(forName: fixture.context.name)?.isEmpty
                ?? true
        )
        XCTAssertNil(fixture.quota.connect(.api(binding), replacing: nil))
    }

    func testDistinctConnectionsAndFailedReplacementPreserveExistingPeers() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let first = try self.prepared(
            kind: .commandCode,
            account: "first-account",
            now: fixture.context.now
        )
        let firstID = try await self.install(first, fixture: fixture, index: 0)
        let second = try self.prepared(
            kind: .commandCode,
            account: "second-account",
            now: fixture.context.now
        )
        let secondID = try await self.install(second, fixture: fixture, index: 1)
        XCTAssertNotEqual(firstID, secondID)
        let replacement = try self.prepared(
            kind: .commandCode,
            account: "replacement-account",
            now: fixture.context.now
        )
        let task = try XCTUnwrap(
            fixture.quota.connect(.api(try XCTUnwrap(replacement.binding.api)), replacing: firstID)
        )
        try await fixture.gate.waitForSetup(3, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(2, result: .failure(.offline))
        await task.value
        XCTAssertEqual(fixture.quota.connections.count, 2)
        XCTAssertEqual(
            fixture.quota.connections[firstID]?.connection.expectedIdentity?.accountID,
            "first-account"
        )
        XCTAssertNotNil(fixture.quota.connections[secondID])
        let kimi = try self.prepared(
            kind: .kimiChina,
            account: "synthetic-kimi",
            now: fixture.context.now
        )
        XCTAssertNil(
            fixture.quota.connect(.api(try XCTUnwrap(kimi.binding.api)), replacing: firstID)
        )
    }

    func testDisableHideRemovalAndCancellationDefeatLateReplacement() async throws {
        for action in ["disable", "hide", "remove", "cancel"] {
            let fixture = try QuotaTestFixture()
            defer { fixture.close() }
            let first = try self.prepared(
                kind: .commandCode,
                account: "first-account",
                now: fixture.context.now
            )
            let id = try await self.install(first, fixture: fixture, index: 0)
            let next = try self.prepared(
                kind: .commandCode,
                account: "next-account",
                now: fixture.context.now
            )
            let task = try XCTUnwrap(
                fixture.quota.connect(.api(try XCTUnwrap(next.binding.api)), replacing: id)
            )
            try await fixture.gate.waitForSetup(2, deadline: fixture.context.deadline)
            switch action {
            case "disable":
                fixture.quota.setEnabled(false, id: id)

            case "hide":
                fixture.quota.setVisible(false, id: id)

            case "remove":
                fixture.quota.disconnect(id)

            default:
                fixture.quota.cancelConnection()
            }
            await fixture.gate.completeSetup(1, result: .success(next))
            await task.value
            XCTAssertFalse(
                fixture.quota.connections.values.contains { state in
                    state.connection.expectedIdentity?.accountID == "next-account"
                }
            )
            XCTAssertFalse(fixture.quota.setup.isConnecting)
        }
    }

    func testWrongPreparedKindKeyOrProviderCannotPublish() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let requested = try self.prepared(
            kind: .commandCode,
            account: "requested",
            now: fixture.context.now
        )
        let wrong = try self.prepared(kind: .kimiChina, account: "wrong", now: fixture.context.now)
        let binding = try XCTUnwrap(requested.binding.api)
        let task = try XCTUnwrap(fixture.quota.connect(.api(binding), replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(0, result: .success(wrong))
        await task.value
        XCTAssertTrue(fixture.quota.connections.isEmpty)
        XCTAssertEqual(
            fixture.quota.setup.message(source: .api(.commandCode)),
            "Invalid limit response"
        )

        let wrongKey = try self.prepared(
            kind: .commandCode,
            account: "wrong-key",
            now: fixture.context.now
        )
        let wrongKeyTask = try XCTUnwrap(fixture.quota.connect(.api(binding), replacing: nil))
        try await fixture.gate.waitForSetup(2, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(1, result: .success(wrongKey))
        await wrongKeyTask.value
        XCTAssertTrue(fixture.quota.connections.isEmpty)
        XCTAssertEqual(
            fixture.quota.setup.message(source: .api(.commandCode)),
            "Invalid limit response"
        )
    }

    func testFirstUnsupportedManualSetupKeepsFallbackScopedToProvider() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let binding = try QuotaAPIBinding(
            kind: .commandCode,
            key: QuotaAPIKey(id: UUID(), value: "fixture-key")
        )
        let task = try XCTUnwrap(fixture.quota.connect(.api(binding), replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(0, result: .failure(.unsupported))
        await task.value
        XCTAssertTrue(fixture.quota.connections.isEmpty)
        XCTAssertTrue(fixture.quota.setup.savedKeys.isEmpty)
        XCTAssertEqual(
            fixture.quota.setup.message(source: .api(.commandCode)),
            QuotaFailure.unsupported.message
        )
        XCTAssertNil(fixture.quota.setup.message(source: .api(.kimiChina)))
        XCTAssertTrue(QuotaAPIKind.commandCode.fallback.contains("Studio"))
        XCTAssertTrue(QuotaAPIKind.kimiChina.fallback.contains("Console"))
    }

    func testPendingAPISetupCannotEnableCLICancelVisibility() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let binding = try QuotaAPIBinding(
            kind: .commandCode,
            key: QuotaAPIKey(id: UUID(), value: "fixture-key")
        )
        let task = try XCTUnwrap(fixture.quota.connect(.api(binding), replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
        XCTAssertTrue(fixture.quota.setup.isConnecting(source: .api(.commandCode)))
        XCTAssertFalse(
            fixture.quota.setup.isConnecting(
                source: .client(.init(url: URL(fileURLWithPath: "/synthetic/client"), kind: .codex))
            )
        )
        fixture.quota.cancelConnection()
        await fixture.gate.completeSetup(0, result: .failure(.offline))
        await task.value
        XCTAssertFalse(fixture.quota.setup.isConnecting)
    }

    private func install(
        _ prepared: QuotaPrepared,
        fixture: QuotaTestFixture,
        index: Int
    ) async throws -> UUID {
        let binding = try XCTUnwrap(prepared.binding.api)
        let task = try XCTUnwrap(fixture.quota.connect(.api(binding), replacing: nil))
        try await fixture.gate.waitForSetup(index + 1, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(index, result: .success(prepared))
        await task.value
        return try XCTUnwrap(
            fixture.quota.connections.values.first { state in
                state.connection.apiBinding?.key.id == binding.key.id
            }?.id
        )
    }

    private func prepared(kind: QuotaAPIKind, account: String, now: Date) throws -> QuotaPrepared {
        let binding = try QuotaAPIBinding(
            kind: kind,
            key: QuotaAPIKey(id: UUID(), value: "fixture-key")
        )
        let identity = try QuotaIdentity(
            providerID: kind == .commandCode ? "commandcode" : "kimi",
            accountID: account,
            workspaceID: "synthetic-org"
        )
        let reading = QuotaReading(
            identity: identity,
            plan: "Synthetic plan",
            windows: [
                try QuotaReadingWindow(
                    id: "session",
                    name: "Session (5h)",
                    usedPercent: 20,
                    isBlocked: false,
                    resetAt: nil,
                    resetRule: "Reset time unavailable"
                )
            ],
            observedAt: now,
            isComplete: true
        )
        return QuotaPrepared(binding: .api(binding), reading: reading)
    }
}
