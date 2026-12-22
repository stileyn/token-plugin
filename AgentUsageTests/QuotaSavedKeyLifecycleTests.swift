import Foundation
import XCTest

struct SavedConnection {
    let id: UUID
    let entry: QuotaSavedKey
}

@MainActor
func preparedAPI(
    key: QuotaAPIKey,
    now: Date
) throws -> QuotaPrepared {
    let identity = try QuotaIdentity(
        providerID: "commandcode",
        accountID: "synthetic-account",
        workspaceID: "synthetic-org"
    )
    let reading = QuotaReading(
        identity: identity,
        plan: "Synthetic plan",
        windows: [],
        observedAt: now,
        isComplete: true
    )
    return QuotaPrepared(
        binding: .api(QuotaAPIBinding(kind: .commandCode, key: key)),
        reading: reading
    )
}

@MainActor
func installAPI(
    _ prepared: QuotaPrepared,
    fixture: QuotaTestFixture,
    setupIndex: Int
) async throws -> UUID {
    let binding = try XCTUnwrap(prepared.binding.api)
    let task = try XCTUnwrap(fixture.quota.connect(.api(binding), replacing: nil))
    try await fixture.gate.waitForSetup(setupIndex + 1, deadline: fixture.context.deadline)
    await fixture.gate.completeSetup(setupIndex, result: .success(prepared))
    await task.value
    return try XCTUnwrap(
        fixture.quota.connections.values.first { state in
            state.connection.apiBinding?.key.id == binding.key.id
        }?.id
    )
}

@MainActor
private func saveCurrentAPI(
    _ prepared: QuotaPrepared,
    fixture: QuotaTestFixture
) async throws -> SavedConnection {
    let id = try await installAPI(prepared, fixture: fixture, setupIndex: 0)
    await fixture.secrets.configure(saveGate: false, readGate: false, rejectsForget: false)
    let task = try XCTUnwrap(fixture.quota.saveKey(id))
    await task.value
    let entry = try XCTUnwrap(fixture.quota.connections[id]?.savedKey)
    return SavedConnection(id: id, entry: entry)
}

@MainActor
final class QuotaSavedKeyLifecycleTests: XCTestCase {
    func testSavePromotesExactIntentAndDerivesSavedStatus() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let saved = try await saveCurrentAPI(
            try preparedAPI(key: key, now: fixture.context.now),
            fixture: fixture
        )
        XCTAssertFalse(saved.entry.cleanupOnly)
        let stored = await fixture.secrets.contains(saved.entry)
        XCTAssertTrue(stored)
        let state = fixture.quota.connections[saved.id]
        XCTAssertEqual(fixture.quota.setup.keyStatus(state), "Key saved")
    }

    func testLostSaveIntentCompensatesOnlyItsCreatedItem() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let prepared = try preparedAPI(key: key, now: fixture.context.now)
        let id = try await installAPI(prepared, fixture: fixture, setupIndex: 0)
        await fixture.secrets.configure(saveGate: true, readGate: false, rejectsForget: false)
        let task = try XCTUnwrap(fixture.quota.saveKey(id))
        try await fixture.secrets.wait(
            for: .save,
            count: 1,
            deadline: fixture.context.deadline
        )
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        let intent = try XCTUnwrap(preferences.savedKeys().first)
        try preferences.removeKey(intent)
        await fixture.secrets.release()
        await task.value
        let stored = await fixture.secrets.contains(intent)
        XCTAssertFalse(stored)
        XCTAssertTrue(try preferences.savedKeys().isEmpty)
        XCTAssertNil(fixture.quota.connections[id]?.savedKey)
    }

    func testForgetClearsSavedStatusAndKeepsInMemoryConnection() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let saved = try await saveCurrentAPI(
            try preparedAPI(key: key, now: fixture.context.now),
            fixture: fixture
        )
        let task = try XCTUnwrap(fixture.quota.forgetKey(saved.entry))
        await task.value
        XCTAssertTrue(
            try QuotaConsentPreferences(defaults: fixture.context.defaults).savedKeys().isEmpty
        )
        let stored = await fixture.secrets.contains(saved.entry)
        XCTAssertFalse(stored)
        let state = fixture.quota.connections[saved.id]
        XCTAssertEqual(state?.isEligible, true)
        XCTAssertNil(state?.savedKey)
        XCTAssertNil(fixture.quota.setup.keyStatus(state))
    }

    func testLateSaveCleanupRetryClearsItsConnectionMessage() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let prepared = try preparedAPI(key: key, now: fixture.context.now)
        let id = try await installAPI(prepared, fixture: fixture, setupIndex: 0)
        await fixture.secrets.configure(saveGate: true, readGate: false, rejectsForget: false)
        let save = try XCTUnwrap(fixture.quota.saveKey(id))
        try await fixture.secrets.wait(
            for: .save,
            count: 1,
            deadline: fixture.context.deadline
        )
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        let intent = try XCTUnwrap(preferences.savedKeys().first)
        await fixture.secrets.configure(saveGate: false, readGate: false, rejectsForget: true)
        XCTAssertTrue(fixture.quota.setEnabled(false, id: id))
        await fixture.secrets.release()
        await save.value
        let stored = await fixture.secrets.contains(intent)
        XCTAssertTrue(stored)
        XCTAssertNotNil(fixture.quota.setup.keyStatus(fixture.quota.connections[id]))
        await fixture.secrets.configure(saveGate: false, readGate: false, rejectsForget: false)
        let retry = try XCTUnwrap(fixture.quota.forgetKey(intent))
        await retry.value
        XCTAssertTrue(try preferences.savedKeys().isEmpty)
        let retained = await fixture.secrets.contains(intent)
        XCTAssertFalse(retained)
        XCTAssertNil(fixture.quota.setup.keyStatus(fixture.quota.connections[id]))
    }

    func testLateCleanupRetryPreservesUnrelatedConnectionMessage() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let firstKey = try QuotaAPIKey(id: UUID(), value: "fixture-first")
        let first = try preparedAPI(key: firstKey, now: fixture.context.now)
        let firstID = try await installAPI(first, fixture: fixture, setupIndex: 0)
        let secondKey = try QuotaAPIKey(id: UUID(), value: "fixture-second")
        let second = try preparedAPI(key: secondKey, now: fixture.context.now)
        let secondID = try await installAPI(second, fixture: fixture, setupIndex: 1)
        await fixture.secrets.configure(saveGate: true, readGate: false, rejectsForget: false)
        let save = try XCTUnwrap(fixture.quota.saveKey(firstID))
        try await fixture.secrets.wait(for: .save, count: 1, deadline: fixture.context.deadline)
        let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
        let intent = try XCTUnwrap(preferences.savedKeys().first)
        await fixture.secrets.configure(saveGate: false, readGate: false, rejectsForget: true)
        XCTAssertTrue(fixture.quota.setEnabled(false, id: firstID))
        await fixture.secrets.release()
        await save.value
        try preferences.saveKey(
            QuotaSavedKey(
                id: secondKey.id,
                kind: .commandCode,
                creation: UUID(),
                cleanupOnly: false
            )
        )
        XCTAssertNil(fixture.quota.saveKey(secondID))
        let secondMessage = fixture.quota.setup.keyStatus(fixture.quota.connections[secondID])
        XCTAssertNotNil(secondMessage)
        await fixture.secrets.configure(saveGate: false, readGate: false, rejectsForget: false)
        let retry = try XCTUnwrap(fixture.quota.forgetKey(intent))
        await retry.value
        XCTAssertNil(fixture.quota.setup.keyStatus(fixture.quota.connections[firstID]))
        XCTAssertEqual(
            fixture.quota.setup.keyStatus(fixture.quota.connections[secondID]),
            secondMessage
        )
    }

    func testFailedForgetIsRetryableAndSuccessfulResaveRestoresStatus() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let saved = try await saveCurrentAPI(
            try preparedAPI(key: key, now: fixture.context.now),
            fixture: fixture
        )
        await fixture.secrets.configure(
            saveGate: false,
            readGate: false,
            rejectsForget: true
        )
        let failed = try XCTUnwrap(fixture.quota.forgetKey(saved.entry))
        await failed.value
        let pending = saved.entry.cleanupIntent
        XCTAssertNotNil(fixture.quota.setup.savedKeyStatus(pending))
        XCTAssertEqual(fixture.quota.connections[saved.id]?.isEligible, true)
        await fixture.secrets.configure(
            saveGate: false,
            readGate: false,
            rejectsForget: false
        )
        let retry = try XCTUnwrap(fixture.quota.forgetKey(pending))
        await retry.value
        XCTAssertNil(fixture.quota.setup.savedKeyStatus(pending))
        let resave = try XCTUnwrap(fixture.quota.saveKey(saved.id))
        await resave.value
        XCTAssertEqual(
            fixture.quota.setup.keyStatus(fixture.quota.connections[saved.id]),
            "Key saved"
        )
    }

    func testGatedForgetReleasesOwnerAndStillCleansExactMetadata() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = QuotaConsentPreferences(defaults: context.defaults)
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let entry = QuotaSavedKey(
            id: key.id,
            kind: .commandCode,
            creation: UUID(),
            cleanupOnly: false
        )
        try preferences.saveKey(entry)
        let store = QuotaSecretTestStore()
        await store.seed(key, entry: entry)
        await store.gateForget(true)
        let reader = QuotaReader(
            prepare: { _ in
                throw QuotaFailure.offline
            },
            fetch: { _ in
                throw QuotaFailure.offline
            },
            secrets: store.store,
            report: { _ in
                throw QuotaFailure.unsupported
            }
        )
        var quota: QuotaCoordinator? = QuotaCoordinator(
            initial: [],
            preferences: preferences,
            reader: reader,
            policy: .standard,
            now: { context.now },
            sleep: { try await Task.sleep(for: $0) }
        )
        weak let owner = quota
        let forget = try XCTUnwrap(quota?.forgetKey(entry))
        try await store.wait(for: .forget, count: 1, deadline: context.deadline)
        quota = nil
        while owner != nil {
            guard ContinuousClock.now < context.deadline else {
                XCTFail("Coordinator remained retained during gated deletion")
                break
            }
            try await Task.sleep(for: .milliseconds(1))
        }
        XCTAssertNil(owner)
        await store.release()
        await forget.value
        XCTAssertTrue(try preferences.savedKeys().isEmpty)
        let stored = await store.contains(entry)
        XCTAssertFalse(stored)
    }
}
