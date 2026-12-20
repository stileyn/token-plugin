import Foundation
import XCTest

@MainActor
final class QuotaSavedKeyMetadataTests: XCTestCase {
    func testIntentAndSelectableMetadataContainNoKeyOrAccountAndRestoreWithoutIO() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = QuotaConsentPreferences(defaults: context.defaults)
        let store = QuotaSecretTestStore()
        var entry = QuotaSavedKey(
            id: UUID(),
            kind: .commandCode,
            creation: UUID(),
            cleanupOnly: true
        )
        try preferences.saveKey(entry)
        XCTAssertEqual(try preferences.savedKeys(), [entry])
        let payload = try XCTUnwrap(
            context.defaults.data(forKey: QuotaConsentPreferences.savedItems)
        )
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [[String: Any]])
        XCTAssertEqual(
            Set(try XCTUnwrap(object.first).keys),
            ["id", "kind", "creation", "cleanupOnly"]
        )
        entry.cleanupOnly = false
        try preferences.saveKey(entry)
        let restored = QuotaConsentPreferences(defaults: context.defaults)
        XCTAssertEqual(try restored.savedKeys(), [entry])
        let calls = await store.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func testUnknownCorruptOrDuplicateMetadataIsPreservedWithoutNativeWrites() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = QuotaConsentPreferences(defaults: context.defaults)
        let entry = QuotaSavedKey(id: UUID(), kind: .kimiChina, creation: UUID(), cleanupOnly: true)
        let values: [Any] = [
            "not-data", Data("invalid".utf8), try JSONEncoder().encode([entry, entry]),
        ]
        for value in values {
            context.defaults.set(value, forKey: QuotaConsentPreferences.savedItems)
            XCTAssertThrowsError(try preferences.savedKeys())
            XCTAssertThrowsError(try preferences.saveKey(entry))
            XCTAssertThrowsError(try preferences.removeKey(entry))
            if let data = value as? Data {
                XCTAssertEqual(
                    context.defaults.data(forKey: QuotaConsentPreferences.savedItems),
                    data
                )
            } else {
                XCTAssertEqual(
                    context.defaults.string(forKey: QuotaConsentPreferences.savedItems),
                    "not-data"
                )
            }
        }
    }

    func testDifferentCreationOrProviderCannotOverwriteOrRemoveOwnedMetadata() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = QuotaConsentPreferences(defaults: context.defaults)
        let first = QuotaSavedKey(
            id: UUID(),
            kind: .kimiChina,
            creation: UUID(),
            cleanupOnly: false
        )
        try preferences.saveKey(first)
        for other in [
            QuotaSavedKey(
                id: first.id,
                kind: .kimiInternational,
                creation: first.creation,
                cleanupOnly: true
            ),
            QuotaSavedKey(id: first.id, kind: first.kind, creation: UUID(), cleanupOnly: true),
        ] {
            XCTAssertThrowsError(try preferences.saveKey(other))
            try preferences.removeKey(other)
            XCTAssertEqual(try preferences.savedKeys(), [first])
        }
    }

    func testInterruptedDuplicateIntentCannotDeleteOlderNativeItemInDouble() async throws {
        let store = QuotaSecretTestStore()
        let id = UUID()
        let older = QuotaSavedKey(id: id, kind: .commandCode, creation: UUID(), cleanupOnly: false)
        let intent = QuotaSavedKey(id: id, kind: older.kind, creation: UUID(), cleanupOnly: true)
        let key = try QuotaAPIKey(id: id, value: "fixture-key")
        await store.seed(key, entry: older)
        do {
            try await store.store.save(key, intent)
            XCTFail("Duplicate overwrote existing item")
        } catch { XCTAssertEqual(error as? QuotaSecretFailure, .duplicate) }
        try await store.store.forget(intent)
        let retained = await store.contains(older)
        XCTAssertTrue(retained)
    }
}
