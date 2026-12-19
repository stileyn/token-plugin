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

    func load(source: LocalHistorySource) -> LocalSourceSelection? {
        guard let data = self.defaults.data(forKey: source.preferenceKey) else {
            return nil
        }
        return try? JSONDecoder().decode(LocalSourceSelection.self, from: data)
    }

    func save(_ selection: LocalSourceSelection?, source: LocalHistorySource) throws {
        if let selection {
            let data = try JSONEncoder().encode(selection)
            self.defaults.set(data, forKey: source.preferenceKey)
        } else {
            self.defaults.removeObject(forKey: source.preferenceKey)
        }
    }
}
