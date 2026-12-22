import Foundation

@MainActor
struct QuotaConsentPreferences {
    private struct ReportChoice: Codable, Equatable {
        static let version = 1
        let version: Int
        let enabled: Bool
    }

    private static let limitsKeyPrefix = "quota.limits."
    private static let reportsKeyPrefix = "quota.reports."
    static let savedItems = "quota.saved-items.v1"
    static let subscriptionLayout = "quota.subscription-layout.v1"
    private let defaults: UserDefaults

    var reportStore: QuotaReportStore {
        QuotaReportStore(defaults: self.defaults)
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func enabled(for connection: QuotaConnection) -> Bool {
        self.choice(for: connection, prefix: Self.limitsKeyPrefix)
    }

    func reportsEnabled(for connection: QuotaConnection) -> Bool {
        guard connection.binding == nil, connection.isVerified,
            let data = self.defaults.data(forKey: Self.reportsKeyPrefix + connection.id.uuidString),
            let choice = try? JSONDecoder().decode(ReportChoice.self, from: data),
            choice.version == ReportChoice.version
        else {
            return false
        }
        return choice.enabled
    }

    private func choice(for connection: QuotaConnection, prefix: String) -> Bool {
        guard connection.binding == nil, connection.isVerified,
            let data = self.defaults.data(forKey: prefix + connection.id.uuidString),
            let enabled = try? JSONDecoder().decode(Bool.self, from: data)
        else {
            return false
        }
        return enabled
    }

    func save(_ enabled: Bool, for connection: QuotaConnection) throws {
        try self.save(enabled, for: connection, prefix: Self.limitsKeyPrefix)
    }

    func saveReports(_ enabled: Bool, for connection: QuotaConnection) throws {
        guard !enabled || connection.isVerified else {
            throw QuotaFailure.authenticationRequired
        }
        guard connection.binding == nil else {
            return
        }
        let choice = ReportChoice(version: ReportChoice.version, enabled: enabled)
        let data = try JSONEncoder().encode(choice)
        self.defaults.set(data, forKey: Self.reportsKeyPrefix + connection.id.uuidString)
    }

    private func save(_ enabled: Bool, for connection: QuotaConnection, prefix: String) throws {
        guard !enabled || connection.isVerified else {
            throw QuotaFailure.authenticationRequired
        }
        guard connection.binding == nil else {
            return
        }
        let data = try JSONEncoder().encode(enabled)
        self.defaults.set(data, forKey: prefix + connection.id.uuidString)
    }

    func remove(_ id: UUID) {
        self.defaults.removeObject(forKey: Self.limitsKeyPrefix + id.uuidString)
        self.defaults.removeObject(forKey: Self.reportsKeyPrefix + id.uuidString)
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
