import Foundation

@MainActor
struct QuotaConsentPreferences {
    private static let keyPrefix = "quota.limits."
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func enabled(for connection: QuotaConnection) -> Bool {
        guard connection.clientBinding == nil, connection.isVerified,
            let data = self.defaults.data(forKey: Self.keyPrefix + connection.id.uuidString),
            let enabled = try? JSONDecoder().decode(Bool.self, from: data)
        else {
            return false
        }
        return enabled
    }

    func save(_ enabled: Bool, for connection: QuotaConnection) throws {
        guard !enabled || connection.isVerified else {
            throw QuotaFailure.authenticationRequired
        }
        guard connection.clientBinding == nil else {
            return
        }
        let data = try JSONEncoder().encode(enabled)
        self.defaults.set(data, forKey: Self.keyPrefix + connection.id.uuidString)
    }

    func remove(_ id: UUID) {
        self.defaults.removeObject(forKey: Self.keyPrefix + id.uuidString)
    }
}
