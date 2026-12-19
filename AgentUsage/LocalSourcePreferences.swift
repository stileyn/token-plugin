import Foundation

struct LocalSourceSelection: Codable, Equatable, Sendable {
    let bookmark: Data
    let isEnabled: Bool
}

@MainActor
final class LocalSourcePreferences {
    static let selectionKey = "localOpenCodeSource"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func load() -> LocalSourceSelection? {
        guard let data = self.defaults.data(forKey: Self.selectionKey) else {
            return nil
        }
        return try? JSONDecoder().decode(LocalSourceSelection.self, from: data)
    }

    func save(_ selection: LocalSourceSelection?) throws {
        if let selection {
            let data = try JSONEncoder().encode(selection)
            self.defaults.set(data, forKey: Self.selectionKey)
        } else {
            self.defaults.removeObject(forKey: Self.selectionKey)
        }
    }
}
