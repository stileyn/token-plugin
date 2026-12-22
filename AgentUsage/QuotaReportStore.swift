import Foundation

struct AccountReportCache: Equatable, Codable, Sendable {
    static let version = 1
    static let keyPrefix = "quota.report-cache.v1."
    static let maximumDays = AccountReportReading.maximumDays

    let version: Int
    let providerID: String
    let accountID: String
    let workspaceID: String?
    let days: [AccountReportDay]
    let lifetimeTokens: Int?
    let cycle: AccountReportCycle?
    let lastRetrieval: Date

    var identity: QuotaIdentity? {
        try? QuotaIdentity(
            providerID: self.providerID,
            accountID: self.accountID,
            workspaceID: self.workspaceID
        )
    }

    init?(reading: AccountReportReading, previous: AccountReportCache?) {
        guard reading.identity == previous?.identity ?? reading.identity else {
            return nil
        }
        guard !reading.days.isEmpty || previous == nil else {
            return nil
        }
        let replaced = Set(reading.days.map(\.date))
        let retained = (previous?.days ?? []).filter { !replaced.contains($0.date) }
        let merged = (retained + reading.days).sorted { $0.date < $1.date }
        guard merged.count <= Self.maximumDays else {
            return nil
        }
        self.version = Self.version
        self.providerID = reading.identity.providerID
        self.accountID = reading.identity.accountID
        self.workspaceID = reading.identity.workspaceID
        self.days = merged
        self.lifetimeTokens = reading.lifetimeTokens ?? previous?.lifetimeTokens
        self.cycle = reading.cycle ?? previous?.cycle
        self.lastRetrieval = reading.observedAt
    }

    func matches(_ identity: QuotaIdentity) -> Bool {
        self.version == Self.version && self.identity == identity
    }
}

struct QuotaReportStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func cache(for connection: QuotaConnection) -> AccountReportCache? {
        guard let identity = connection.verifiedIdentity,
            let data = self.defaults.data(
                forKey: AccountReportCache.keyPrefix + connection.id.uuidString
            )
        else {
            return nil
        }
        guard let record = try? JSONDecoder().decode(AccountReportCache.self, from: data),
            record.matches(identity)
        else {
            self.purge(connection.id)
            return nil
        }
        return record
    }

    func save(_ cache: AccountReportCache, for connection: QuotaConnection) -> Bool {
        guard let identity = connection.verifiedIdentity, cache.matches(identity) else {
            return false
        }
        guard let data = try? JSONEncoder().encode(cache) else {
            return false
        }
        self.defaults.set(data, forKey: AccountReportCache.keyPrefix + connection.id.uuidString)
        return true
    }

    func purge(_ id: UUID) {
        self.defaults.removeObject(forKey: AccountReportCache.keyPrefix + id.uuidString)
    }
}
