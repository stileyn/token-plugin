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
    return try XCTUnwrap(fixture.quota.connections.keys.first)
}

@MainActor
private func saveCurrentAPI(
    _ prepared: QuotaPrepared,
    fixture: QuotaTestFixture,
    gated: Bool = false
) async throws -> SavedConnection {
    let id = try await installAPI(prepared, fixture: fixture, setupIndex: 0)
    await fixture.secrets.configure(
        saveGate: gated,
        readGate: false,
        rejectsForget: false
    )
    let task = try XCTUnwrap(fixture.quota.saveKey(id))
    if !gated {
        await task.value
    }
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
}
