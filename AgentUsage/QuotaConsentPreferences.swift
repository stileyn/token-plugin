import Foundation

@MainActor
struct QuotaConsentPreferences {
    private static let keyPrefix = "quota.limits."
    static let savedItems = "quota.saved-items.v1"
    static let subscriptionLayout = "quota.subscription-layout.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func enabled(for connection: QuotaConnection) -> Bool {
        guard connection.binding == nil, connection.isVerified,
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
        guard connection.binding == nil else {
            return
        }
        let data = try JSONEncoder().encode(enabled)
        self.defaults.set(data, forKey: Self.keyPrefix + connection.id.uuidString)
    }

    func remove(_ id: UUID) {
        self.defaults.removeObject(forKey: Self.keyPrefix + id.uuidString)
    }

    func savedKeys() throws -> [QuotaSavedKey] {
        guard let value = self.defaults.object(forKey: Self.savedItems) else {
            return []
        }
        guard let data = value as? Data,
            let entries = try? JSONDecoder().decode([QuotaSavedKey].self, from: data),
            Set(entries.map(\.id)).count == entries.count
        else { throw QuotaSecretFailure.unavailable }
        return entries
    }

    func saveKey(_ entry: QuotaSavedKey) throws {
        var entries = try self.savedKeys()
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            guard entries[index].hasSameItem(as: entry)
            else {
                throw QuotaSecretFailure.duplicate
            }
            guard entries[index] != entry else {
                return
            }
            entries[index] = entry
        } else {
            entries.append(entry)
        }
        self.defaults.set(try JSONEncoder().encode(entries), forKey: Self.savedItems)
    }

    func removeKey(_ entry: QuotaSavedKey) throws {
        let previous = try self.savedKeys()
        let entries = previous.filter { current in
            !current.hasSameItem(as: entry)
        }
        guard entries != previous else {
            return
        }
        self.defaults.set(try JSONEncoder().encode(entries), forKey: Self.savedItems)
    }

    func subscriptionLayout() throws -> QuotaSubscriptionLayoutRecord? {
        guard let value = self.defaults.object(forKey: Self.subscriptionLayout) else {
            return nil
        }
        guard let data = value as? Data else {
            throw QuotaSubscriptionLayoutError.invalid
        }
        return try JSONDecoder().decode(QuotaSubscriptionLayoutRecord.self, from: data)
    }

    func saveSubscriptionLayout(_ record: QuotaSubscriptionLayoutRecord) throws {
        let data = try JSONEncoder().encode(record)
        self.defaults.set(data, forKey: Self.subscriptionLayout)
    }
}
