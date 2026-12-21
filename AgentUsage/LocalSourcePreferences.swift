import Foundation

struct LocalSourceSelection: Codable, Equatable, Sendable {
    let bookmark: Data
    let isEnabled: Bool
}

@MainActor
final class LocalSourcePreferences {
    static let providerAliasesKey = "localProviderAliases"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    static func blockedReason(for kind: LocalHistorySource) -> String {
        "Saved \(kind.rawValue) source settings could not be decoded"
    }

    func restore() -> (
        lists: [LocalHistorySource: LocalSourceList], blocked: [LocalHistorySource: String]
    ) {
        var lists: [LocalHistorySource: LocalSourceList] = [:]
        var blocked: [LocalHistorySource: String] = [:]
        for kind in LocalHistorySource.allCases {
            do { lists[kind] = try self.loadList(source: kind) } catch {
                blocked[kind] = Self.blockedReason(for: kind)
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

    func loadProviderAliases() throws -> LocalProviderAliasRecord? {
        guard let value = self.defaults.object(forKey: Self.providerAliasesKey) else {
            return nil
        }
        guard let data = value as? Data else {
            throw LocalProviderAliasError.invalidStorage
        }
        do {
            return try JSONDecoder().decode(LocalProviderAliasRecord.self, from: data)
        } catch let error as LocalProviderAliasError {
            throw error
        } catch {
            throw LocalProviderAliasError.invalidStorage
        }
    }

    @discardableResult
    func saveProviderAliases(_ record: LocalProviderAliasRecord) throws -> Bool {
        if let prior = try self.loadProviderAliases(), prior == record {
            return false
        }
        let data = try JSONEncoder().encode(record)
        self.defaults.set(data, forKey: Self.providerAliasesKey)
        return true
    }

    func resetProviderAliases() {
        self.defaults.removeObject(forKey: Self.providerAliasesKey)
    }
}
