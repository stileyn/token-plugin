import Foundation
import Testing

@MainActor
struct LocalSourcePreferencesTests {
    private func isolatedDefaults(
        _ body: (UserDefaults) throws -> Void
    ) throws {
        let name = "LocalSourcePreferencesTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test
    func firstUseHasNoEnabledSource() throws {
        try self.isolatedDefaults { defaults in
            let restored = try LocalSourcePreferences(defaults: defaults).loadList(
                source: .openCode
            )
            #expect(restored == nil)
        }
    }

    @Test
    func selectedSourceAndDisabledChoiceRestoreAcrossOwners() throws {
        try self.isolatedDefaults { defaults in
            let preferences = LocalSourcePreferences(defaults: defaults)
            let bookmark = Data([1, 2, 3])
            let id = UUID()
            let enabled = try LocalSourceList(
                stores: [LocalHistoryStore(id: id, bookmark: bookmark, isEnabled: true)],
                isLegacy: false
            )
            try preferences.saveList(enabled, source: .openCode)
            let restoredEnabled = try LocalSourcePreferences(defaults: defaults).loadList(
                source: .openCode
            )
            #expect(restoredEnabled == enabled)
            let disabled = try LocalSourceList(
                stores: [LocalHistoryStore(id: id, bookmark: bookmark, isEnabled: false)],
                isLegacy: false
            )
            try preferences.saveList(disabled, source: .openCode)
            let restoredDisabled = try LocalSourcePreferences(defaults: defaults).loadList(
                source: .openCode
            )
            #expect(restoredDisabled == disabled)
        }
    }

    @Test
    func removalPreservesUnrelatedPreferencesAndInvalidStorageCannotEnableARead() throws {
        try self.isolatedDefaults { defaults in
            defaults.set("preserved", forKey: "unrelated")
            let preferences = LocalSourcePreferences(defaults: defaults)
            let corrupted = Data("invalid synthetic selection".utf8)
            defaults.set(corrupted, forKey: LocalHistorySource.openCode.preferenceKey)
            #expect(throws: (any Error).self) { try preferences.loadList(source: .openCode) }
            let list = try LocalSourceList(
                stores: [
                    LocalHistoryStore(id: UUID(), bookmark: Data([4]), isEnabled: true)
                ],
                isLegacy: false
            )
            #expect(throws: (any Error).self) {
                try preferences.saveList(list, source: .openCode)
            }
            #expect(defaults.data(forKey: LocalHistorySource.openCode.preferenceKey) == corrupted)
            defaults.removeObject(forKey: LocalHistorySource.openCode.preferenceKey)
            try preferences.saveList(list, source: .openCode)
            let empty = try LocalSourceList(stores: [], isLegacy: false)
            try preferences.saveList(empty, source: .openCode)
            let restoredEmpty = try preferences.loadList(source: .openCode)
            #expect(restoredEmpty?.stores.isEmpty == true)
            #expect(defaults.string(forKey: "unrelated") == "preserved")
        }
    }
}
