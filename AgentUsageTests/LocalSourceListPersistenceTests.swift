import Foundation
import XCTest

@MainActor
final class LocalSourceListPersistenceTests: XCTestCase {
    func testLegacyRestoresWithoutWritingAndRenewalKeepsLegacyEncoding() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let old = LocalSourceSelection(bookmark: Data([1]), isEnabled: false)
        let bytes = try JSONEncoder().encode(old)
        let kind = LocalHistorySource.codex
        context.defaults.set(bytes, forKey: kind.preferenceKey)
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        let restored = try XCTUnwrap(preferences.loadList(source: kind))
        XCTAssertTrue(restored.isLegacy)
        XCTAssertEqual(restored.stores.first?.isEnabled, false)
        XCTAssertEqual(context.defaults.data(forKey: kind.preferenceKey), bytes)
        XCTAssertFalse(try preferences.saveList(restored, source: kind))
        let current = try XCTUnwrap(restored.stores.first)
        let renewed = LocalHistoryStore(id: current.id, bookmark: Data([2]), isEnabled: false)
        let renewal = try LocalSourceList(stores: [renewed], isLegacy: true)
        XCTAssertTrue(try preferences.saveList(renewal, source: kind))
        let saved = try XCTUnwrap(context.defaults.data(forKey: kind.preferenceKey))
        let decoded = try JSONDecoder().decode(LocalSourceSelection.self, from: saved)
        XCTAssertEqual(decoded.bookmark, renewed.bookmark)
        XCTAssertFalse(decoded.isEnabled)
        XCTAssertEqual(renewal.stores.first?.id, current.id)
    }

    func testExplicitVersionOneChangePersistsOrderedConsentAndSkipsUnchangedWrites() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        let first = LocalHistoryStore(id: UUID(), bookmark: Data([1]), isEnabled: true)
        let second = LocalHistoryStore(id: UUID(), bookmark: Data([2]), isEnabled: false)
        let list = try LocalSourceList(stores: [second, first], isLegacy: false)
        XCTAssertTrue(try preferences.saveList(list, source: .openCode))
        XCTAssertEqual(try preferences.loadList(source: .openCode), list)
        let key = LocalHistorySource.openCode.preferenceKey
        let bytes = try XCTUnwrap(context.defaults.data(forKey: key))
        XCTAssertFalse(try preferences.saveList(list, source: .openCode))
        XCTAssertEqual(context.defaults.data(forKey: key), bytes)
        XCTAssertThrowsError(try JSONDecoder().decode(LocalSourceSelection.self, from: bytes))
        XCTAssertNil(try preferences.loadList(source: .codex))
    }

    func testUnknownOrCorruptBytesArePreservedWithoutBlockingAnotherClient() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        let empty = try LocalSourceList(stores: [], isLegacy: false)
        let key = LocalHistorySource.codex.preferenceKey
        for json in ["{\"version\":2,\"stores\":[]}", "not JSON"] {
            let bytes = Data(json.utf8)
            context.defaults.set(bytes, forKey: key)
            XCTAssertThrowsError(try preferences.loadList(source: .codex))
            XCTAssertThrowsError(try preferences.saveList(empty, source: .codex))
            XCTAssertEqual(context.defaults.data(forKey: key), bytes)
            XCTAssertNoThrow(try preferences.saveList(empty, source: .openCode))
        }
    }

    func testPresentUnsupportedPreferenceObjectsArePreservedAndBlocked() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        let empty = try LocalSourceList(stores: [], isLegacy: false)
        let kind = LocalHistorySource.kimiCode
        for value in ["unknown settings" as Any, ["version": 2], 7] {
            context.defaults.set(value, forKey: kind.preferenceKey)
            let saved = context.defaults.object(forKey: kind.preferenceKey) as? NSObject
            XCTAssertThrowsError(try preferences.loadList(source: kind))
            XCTAssertNotNil(preferences.restore().blocked[kind])
            XCTAssertThrowsError(try preferences.saveList(empty, source: kind))
            XCTAssertEqual(context.defaults.object(forKey: kind.preferenceKey) as? NSObject, saved)
            XCTAssertNoThrow(try preferences.saveList(empty, source: .openCode))
        }
    }
}
