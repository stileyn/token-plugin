import Foundation
import XCTest

@MainActor
final class LocalSourceRecoveryTests: XCTestCase {
    func testExplicitResetRecoversOnlyBlockedClientPreferences() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let valid = try LocalSourceList(
            stores: [
                LocalHistoryStore(id: UUID(), bookmark: Data([1, 2, 3]), isEnabled: true)
            ],
            isLegacy: false
        )
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        try preferences.saveList(valid, source: .openCode)
        let corrupt = Data("not a saved source list".utf8)
        let codexKey = LocalHistorySource.codex.preferenceKey
        context.defaults.set(corrupt, forKey: codexKey)
        context.defaults.set("preserved", forKey: "unrelated")
        let fixture = try SQLiteUsageFixture()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        XCTAssertNotNil(history.blockedSources[.codex])
        XCTAssertEqual(history.selectedStores(.openCode), valid.stores)
        XCTAssertFalse(history.resetBlockedSource(.openCode))
        XCTAssertEqual(context.defaults.data(forKey: codexKey), corrupt)

        XCTAssertTrue(history.resetBlockedSource(.codex))
        XCTAssertNil(history.blockedSources[.codex])
        XCTAssertTrue(history.selectedStores(.codex).isEmpty)
        XCTAssertNil(context.defaults.object(forKey: codexKey))
        XCTAssertEqual(
            try preferences.loadList(source: .openCode),
            valid
        )
        XCTAssertEqual(context.defaults.string(forKey: "unrelated"), "preserved")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.url.path))
        XCTAssertFalse(history.resetBlockedSource(.codex))
    }

    func testResettingOnlyBlockedSourceReturnsToSetupState() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let invalid = Data("invalid".utf8)
        let key = LocalHistorySource.openCode.preferenceKey
        context.defaults.set(invalid, forKey: key)
        let history = context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        XCTAssertEqual(history.status, "Saved OpenCode source settings could not be decoded")
        XCTAssertTrue(history.resetBlockedSource(.openCode))
        XCTAssertEqual(history.status, LocalHistoryCoordinator.setupMessage)
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
    }

    func testPreferencesResetRemovesOnlyThatClientKey() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        context.defaults.set("preserved", forKey: "unrelated")
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        let bytes = Data("blocked synthetic value".utf8)
        context.defaults.set(bytes, forKey: LocalHistorySource.kimiCode.preferenceKey)
        preferences.resetSource(.kimiCode)
        XCTAssertNil(context.defaults.object(forKey: LocalHistorySource.kimiCode.preferenceKey))
        XCTAssertEqual(context.defaults.string(forKey: "unrelated"), "preserved")
        let empty = try LocalSourceList(stores: [], isLegacy: false)
        XCTAssertNoThrow(try preferences.saveList(empty, source: .kimiCode))
    }
}
