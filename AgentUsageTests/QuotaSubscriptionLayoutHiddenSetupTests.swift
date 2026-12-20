import Foundation
import XCTest

@MainActor
final class QuotaSubscriptionLayoutHiddenSetupTests: XCTestCase {
    func testHiddenSavedSlotBlocksCredentialReadAndShowDoesNotConnect() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let context = fixture.context
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let entry = self.savedEntry(key: key)
        let savedToken = QuotaSubscriptionID.api(kind: .commandCode, id: entry.id).token
        try await self.savePreferences(
            fixture,
            entries: [entry],
            keys: [(entry, key)],
            order: [savedToken],
            hidden: [savedToken]
        )
        let quota = QuotaLayoutTestSupport.restart(fixture, initial: [])
        XCTAssertNil(quota.connect(.saved(entry), replacing: nil))
        XCTAssertFalse(quota.setup.isConnecting)
        XCTAssertTrue(quota.connections.isEmpty)
        XCTAssertTrue(quota.providers.isEmpty)
        let blockedSetups = await fixture.gate.setups
        XCTAssertTrue(blockedSetups.isEmpty)
        let blockedReads = await fixture.secrets.calls
        XCTAssertTrue(blockedReads.isEmpty)

        XCTAssertTrue(quota.setSubscriptionVisible(true, token: savedToken))
        XCTAssertTrue(quota.connections.isEmpty)
        XCTAssertFalse(quota.setup.isConnecting)
        let setupCount = await fixture.gate.setups.count
        XCTAssertEqual(setupCount, 0)
        let placeholder = try XCTUnwrap(
            quota.providers.first { $0.subscriptionID == savedToken }
        )
        XCTAssertEqual(placeholder.status, "Connection required")
        let task = try XCTUnwrap(quota.connect(.saved(entry), replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: context.deadline)
        let prepared = try preparedAPI(key: key, now: context.now)
        await fixture.gate.completeSetup(0, result: .success(prepared))
        await task.value
        let state = try XCTUnwrap(quota.connections.values.first)
        XCTAssertEqual(state.subscriptionID, savedToken)
        XCTAssertEqual(state.plan, "Synthetic plan")
        XCTAssertTrue(state.isVisible)
        let reads = await fixture.secrets.calls
        XCTAssertEqual(reads.filter { $0 == .read }.count, 1)
    }

    func testHiddenClientSlotBlocksSetupAndShowRequiresExplicitConnect() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let context = fixture.context
        let token = "client:codex"
        try await self.savePreferences(
            fixture,
            entries: [],
            keys: [],
            order: [token],
            hidden: [token]
        )
        let quota = QuotaLayoutTestSupport.restart(fixture, initial: [])
        let request = QuotaSetupRequest.client(
            .init(url: URL(fileURLWithPath: "/synthetic/client"), kind: .codex)
        )
        XCTAssertNil(quota.connect(request, replacing: nil))
        XCTAssertFalse(quota.setup.isConnecting)
        let setups = await fixture.gate.setups
        XCTAssertTrue(setups.isEmpty)
        XCTAssertTrue(quota.setSubscriptionVisible(true, token: token))
        XCTAssertTrue(quota.connections.isEmpty)
        XCTAssertFalse(quota.setup.isConnecting)
        let setupCount = await fixture.gate.setups.count
        XCTAssertEqual(setupCount, 0)
        let placeholder = try XCTUnwrap(quota.providers.first)
        XCTAssertEqual(placeholder.subscriptionID, token)
        XCTAssertEqual(placeholder.status, "Connection required")
        let task = try XCTUnwrap(quota.connect(request, replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: context.deadline)
        await fixture.gate.completeSetup(0, result: .failure(.offline))
        await task.value
        XCTAssertFalse(quota.setup.isConnecting)
        XCTAssertFalse(quota.connections.values.contains { $0.subscriptionID == token })
    }

    func testGatedHideShowRaceRejectsLateResultAndFreshReconnectPublishes() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let context = fixture.context
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let entry = self.savedEntry(key: key)
        let token = QuotaSubscriptionID.api(kind: .commandCode, id: entry.id).token
        try await self.savePreferences(
            fixture,
            entries: [entry],
            keys: [(entry, key)],
            order: [token],
            hidden: []
        )
        await fixture.secrets.configure(saveGate: false, readGate: true, rejectsForget: false)
        let quota = QuotaLayoutTestSupport.restart(fixture, initial: [])
        let request = QuotaSetupRequest.saved(entry)
        let reconnect = try XCTUnwrap(quota.connect(request, replacing: nil))
        try await fixture.secrets.wait(for: .read, count: 1, deadline: context.deadline)
        XCTAssertTrue(quota.setSubscriptionVisible(false, token: token))
        XCTAssertFalse(quota.setup.isConnecting)
        XCTAssertTrue(quota.setSubscriptionVisible(true, token: token))
        await fixture.secrets.configure(saveGate: false, readGate: false, rejectsForget: false)
        await fixture.secrets.release()
        await reconnect.value
        XCTAssertTrue(quota.connections.isEmpty)
        XCTAssertFalse(quota.setup.isConnecting)
        let lateSetups = await fixture.gate.setups
        XCTAssertTrue(lateSetups.isEmpty)
        let placeholder = try XCTUnwrap(
            quota.providers.first { $0.subscriptionID == token }
        )
        XCTAssertEqual(placeholder.status, "Connection required")

        let fresh = try XCTUnwrap(quota.connect(request, replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: context.deadline)
        let prepared = try preparedAPI(key: key, now: context.now)
        await fixture.gate.completeSetup(0, result: .success(prepared))
        await fresh.value
        let state = try XCTUnwrap(quota.connections.values.first)
        XCTAssertEqual(quota.connections.count, 1)
        XCTAssertEqual(state.subscriptionID, token)
        XCTAssertEqual(state.plan, "Synthetic plan")
        XCTAssertTrue(state.isVisible)
        XCTAssertEqual(state.savedKey, entry)
        let reads = await fixture.gate.calls
        XCTAssertTrue(reads.isEmpty)
    }

    func testHidingOneSlotCancelsOnlyItsMatchingPendingSetup() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let context = fixture.context
        let firstKey = try QuotaAPIKey(id: UUID(), value: "fixture-first")
        let first = self.savedEntry(key: firstKey)
        let secondKey = try QuotaAPIKey(id: UUID(), value: "fixture-second")
        let second = self.savedEntry(key: secondKey)
        let firstToken = QuotaSubscriptionID.api(kind: .commandCode, id: first.id).token
        let secondToken = QuotaSubscriptionID.api(kind: .commandCode, id: second.id).token
        try await self.savePreferences(
            fixture,
            entries: [first, second],
            keys: [(first, firstKey), (second, secondKey)],
            order: [firstToken, secondToken],
            hidden: []
        )
        let quota = QuotaLayoutTestSupport.restart(fixture, initial: [])
        let pending = try XCTUnwrap(quota.connect(.saved(second), replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: context.deadline)
        XCTAssertTrue(quota.setup.isConnecting(source: .saved(second)))
        XCTAssertTrue(quota.setSubscriptionVisible(false, token: firstToken))
        XCTAssertTrue(quota.setup.isConnecting(source: .saved(second)))
        XCTAssertTrue(quota.subscriptionLayout.isHidden(firstToken))
        let prepared = try preparedAPI(key: secondKey, now: context.now)
        await fixture.gate.completeSetup(0, result: .success(prepared))
        await pending.value
        XCTAssertFalse(quota.setup.isConnecting)
        let state = try XCTUnwrap(quota.connections.values.first)
        XCTAssertEqual(quota.connections.count, 1)
        XCTAssertEqual(state.subscriptionID, secondToken)
        XCTAssertEqual(state.plan, "Synthetic plan")
        XCTAssertEqual(quota.providers.map(\.subscriptionID), [secondToken])
        let reads = await fixture.secrets.calls
        XCTAssertEqual(reads.filter { $0 == .read }.count, 1)
    }

    private func savedEntry(key: QuotaAPIKey) -> QuotaSavedKey {
        QuotaSavedKey(
            id: key.id,
            kind: .commandCode,
            creation: UUID(),
            cleanupOnly: false
        )
    }

    private func savePreferences(
        _ fixture: QuotaTestFixture,
        entries: [QuotaSavedKey],
        keys: [(QuotaSavedKey, QuotaAPIKey)],
        order: [String],
        hidden: [String]
    ) async throws {
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        for entry in entries {
            try preferences.saveKey(entry)
        }
        for (entry, key) in keys {
            await fixture.secrets.seed(key, entry: entry)
        }
        try preferences.saveSubscriptionLayout(
            QuotaSubscriptionLayoutRecord(order: order, hidden: hidden)
        )
    }

    func testHiddenExistingTargetBlocksReplacementUntilShown() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let context = fixture.context
        let oldKeyID = UUID()
        let old = try QuotaLayoutTestSupport.apiConnection(
            kind: .commandCode,
            account: "old-account",
            keyID: oldKeyID
        )
        XCTAssertTrue(fixture.quota.restore(old))
        let oldToken = QuotaSubscriptionID.api(kind: .commandCode, id: oldKeyID).token
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(false, token: oldToken))
        let newKey = try QuotaAPIKey(id: UUID(), value: "fixture-new-key")
        let request = QuotaSetupRequest.api(
            QuotaAPIBinding(kind: .commandCode, key: newKey)
        )
        XCTAssertNil(fixture.quota.connect(request, replacing: old.id))
        XCTAssertFalse(fixture.quota.setup.isConnecting)
        let blockedSetups = await fixture.gate.setups
        XCTAssertTrue(blockedSetups.isEmpty)
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(true, token: oldToken))
        let task = try XCTUnwrap(fixture.quota.connect(request, replacing: old.id))
        try await fixture.gate.waitForSetup(1, deadline: context.deadline)
        let prepared = try preparedAPI(key: newKey, now: context.now)
        await fixture.gate.completeSetup(0, result: .success(prepared))
        await task.value
        let state = try XCTUnwrap(fixture.quota.connections.values.first)
        XCTAssertEqual(fixture.quota.connections.count, 1)
        XCTAssertEqual(state.connection.apiBinding?.key.id, newKey.id)
        XCTAssertEqual(state.plan, "Synthetic plan")
        XCTAssertTrue(state.isVisible)
        XCTAssertEqual(
            fixture.quota.subscriptionLayout.order,
            [QuotaSubscriptionID.api(kind: .commandCode, id: newKey.id).token]
        )
    }
}
