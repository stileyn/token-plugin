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
            #expect(LocalSourcePreferences(defaults: defaults).load(source: .openCode) == nil)
        }
    }

    @Test
    func selectedSourceAndDisabledChoiceRestoreAcrossOwners() throws {
        try self.isolatedDefaults { defaults in
            let preferences = LocalSourcePreferences(defaults: defaults)
            let bookmark = Data([1, 2, 3])
            let enabled = LocalSourceSelection(bookmark: bookmark, isEnabled: true)
            try preferences.save(enabled, source: .openCode)
            #expect(LocalSourcePreferences(defaults: defaults).load(source: .openCode) == enabled)
            let disabled = LocalSourceSelection(bookmark: bookmark, isEnabled: false)
            try preferences.save(disabled, source: .openCode)
            #expect(LocalSourcePreferences(defaults: defaults).load(source: .openCode) == disabled)
        }
    }

    @Test
    func removalPreservesUnrelatedPreferencesAndInvalidStorageCannotEnableARead() throws {
        try self.isolatedDefaults { defaults in
            defaults.set("preserved", forKey: "unrelated")
            let preferences = LocalSourcePreferences(defaults: defaults)
            let corrupted = Data("invalid synthetic selection".utf8)
            defaults.set(corrupted, forKey: LocalHistorySource.openCode.preferenceKey)
            #expect(preferences.load(source: .openCode) == nil)
            #expect(throws: (any Error).self) {
                try preferences.save(
                    LocalSourceSelection(bookmark: Data([4]), isEnabled: true), source: .openCode
                )
            }
            #expect(defaults.data(forKey: LocalHistorySource.openCode.preferenceKey) == corrupted)
            defaults.removeObject(forKey: LocalHistorySource.openCode.preferenceKey)
            try preferences.save(
                LocalSourceSelection(bookmark: Data([4]), isEnabled: true), source: .openCode
            )
            try preferences.save(nil, source: .openCode)
            #expect(preferences.load(source: .openCode) == nil)
            #expect(defaults.string(forKey: "unrelated") == "preserved")
        }
    }
}
