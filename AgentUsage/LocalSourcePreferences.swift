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

    func restore() -> (
        lists: [LocalHistorySource: LocalSourceList], blocked: [LocalHistorySource: String]
    ) {
        var lists: [LocalHistorySource: LocalSourceList] = [:]
        var blocked: [LocalHistorySource: String] = [:]
        for kind in LocalHistorySource.allCases {
            do { lists[kind] = try self.loadList(source: kind) } catch {
                blocked[kind] = "Saved \(kind.rawValue) source settings could not be decoded"
            }
        }
        return (lists, blocked)
    }

    func loadList(source: LocalHistorySource) throws -> LocalSourceList? {
        guard let value = self.defaults.object(forKey: source.preferenceKey) else {
            return nil
        }
        guard let data = value as? Data else { throw LocalSourceListError.invalidStores }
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

    func resetSource(_ source: LocalHistorySource) {
        self.defaults.removeObject(forKey: source.preferenceKey)
    }
}
