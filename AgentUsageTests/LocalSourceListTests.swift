import Foundation
import XCTest

final class LocalSourceListTests: XCTestCase {
    private func store(enabled: Bool) -> LocalHistoryStore {
        LocalHistoryStore(id: UUID(), bookmark: Data([1, 2, 3]), isEnabled: enabled)
    }

    func testOrderedVersionOneRoundTripPreservesIdentityAndIndependentConsent() throws {
        let first = self.store(enabled: true)
        let second = self.store(enabled: false)
        let list = try LocalSourceList(stores: [second, first], isLegacy: false)
        let bytes = try JSONEncoder().encode(list)
        XCTAssertEqual(try JSONDecoder().decode(LocalSourceList.self, from: bytes), list)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["version", "stores"])
        let stores = try XCTUnwrap(object["stores"] as? [[String: Any]])
        XCTAssertEqual(Set(try XCTUnwrap(stores.first).keys), ["id", "bookmark", "isEnabled"])
    }

    func testLegacyDisabledChoiceRemainsLegacyUntilExplicitChange() throws {
        let previous = LocalSourceSelection(bookmark: Data([1]), isEnabled: false)
        let original = try JSONEncoder().encode(previous)
        let decoded = try JSONDecoder().decode(LocalSourceList.self, from: original)
        XCTAssertTrue(decoded.isLegacy)
        XCTAssertEqual(decoded.stores.count, 1)
        XCTAssertEqual(decoded.stores.first?.bookmark, previous.bookmark)
        XCTAssertEqual(decoded.stores.first?.isEnabled, false)
        let renewed = try JSONEncoder().encode(decoded)
        XCTAssertEqual(try JSONDecoder().decode(LocalSourceSelection.self, from: renewed), previous)
        let migrated = try LocalSourceList(stores: decoded.stores, isLegacy: false)
        let current = try JSONEncoder().encode(migrated)
        XCTAssertEqual(try JSONDecoder().decode(LocalSourceList.self, from: current), migrated)
        XCTAssertThrowsError(try JSONDecoder().decode(LocalSourceSelection.self, from: current))
    }

    func testUnknownVersionNeverFallsBackToLegacyFields() throws {
        let json = """
            {"version":2,"stores":[],"bookmark":"AQ==","isEnabled":true}
            """
        let data = Data(json.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(LocalSourceList.self, from: data)) { error in
            XCTAssertEqual(error as? LocalSourceListError, .unsupportedVersion)
        }
        for malformed in [
            "{}", "{\"stores\":[]}", "{\"version\":\"1\",\"stores\":[]}",
            "{\"version\":1}", "{\"bookmark\":\"AQ==\"}",
            "{\"version\":1,\"stores\":[],\"bookmark\":\"AQ==\",\"isEnabled\":true}",
        ] {
            XCTAssertThrowsError(
                try JSONDecoder().decode(LocalSourceList.self, from: Data(malformed.utf8))
            )
        }
    }

    func testDuplicateStoreIDsAreInvalidAndAnEmptyVersionOneListRestores() throws {
        let store = self.store(enabled: true)
        XCTAssertThrowsError(try LocalSourceList(stores: [store, store], isLegacy: false))
        let empty = try LocalSourceList(stores: [], isLegacy: false)
        let bytes = try JSONEncoder().encode(empty)
        XCTAssertEqual(try JSONDecoder().decode(LocalSourceList.self, from: bytes), empty)
        XCTAssertThrowsError(try LocalSourceList(stores: [], isLegacy: true))
    }
}
