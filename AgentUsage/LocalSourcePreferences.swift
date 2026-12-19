import Foundation

struct LocalSourceSelection: Codable, Equatable, Sendable {
    let bookmark: Data
    let isEnabled: Bool
}

@MainActor
final class LocalSourcePreferences {
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func loadList(source: LocalHistorySource) throws -> LocalSourceList? {
        guard let data = self.defaults.data(forKey: source.preferenceKey) else {
            return nil
        }
        return try JSONDecoder().decode(LocalSourceList.self, from: data)
    }

    @discardableResult
    func saveList(_ list: LocalSourceList, source: LocalHistorySource) throws -> Bool {
        if let prior = try self.loadList(source: source), prior.hasSamePreferences(as: list) {
            return false
        }
        let data = try JSONEncoder().encode(list)
        self.defaults.set(data, forKey: source.preferenceKey)
        return true
    }

    func load(source: LocalHistorySource) -> LocalSourceSelection? {
        guard let list = try? self.loadList(source: source), list.isLegacy,
            let store = list.stores.first
        else { return nil }
        return LocalSourceSelection(bookmark: store.bookmark, isEnabled: store.isEnabled)
    }

    func save(_ selection: LocalSourceSelection?, source: LocalHistorySource) throws {
        if let prior = try self.loadList(source: source), !prior.isLegacy {
            throw LocalSourceListError.unsupportedVersion
        }
        if let selection {
            let data = try JSONEncoder().encode(selection)
            self.defaults.set(data, forKey: source.preferenceKey)
        } else {
            self.defaults.removeObject(forKey: source.preferenceKey)
        }
    }
}
