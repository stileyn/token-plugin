import Foundation

struct AccountReportReading: Equatable, Sendable {
    static let maximumDays = 400

    let identity: QuotaIdentity
    let observedAt: Date
    let days: [AccountReportDay]
    let lifetimeTokens: Int?
    let cycle: AccountReportCycle?

    init(
        identity: QuotaIdentity,
        observedAt: Date,
        days: [AccountReportDay],
        lifetimeTokens: Int?,
        cycle: AccountReportCycle?,
        now: Date
    ) throws {
        let calendar = AccountUTCCalendar.gregorian
        let sorted = days.sorted { $0.date < $1.date }
        guard sorted.count <= Self.maximumDays,
            Set(sorted.map(\.date)).count == sorted.count,
            calendar.startOfDay(for: observedAt) <= calendar.startOfDay(for: now),
            lifetimeTokens.map({ $0 >= 0 }) ?? true
        else {
            throw QuotaFailure.invalidResponse
        }
        self.identity = identity
        self.observedAt = observedAt
        self.days = sorted
        self.lifetimeTokens = lifetimeTokens
        self.cycle = cycle
    }
}

struct AccountReportModelRow: Equatable, Codable, Sendable {
    let provider: String
    let model: String
    let tokens: Int
    let requests: Int?

    init(provider: String, model: String, tokens: Int, requests: Int?) throws {
        guard !provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            tokens >= 0, requests.map({ $0 >= 0 }) ?? true
        else {
            throw QuotaFailure.invalidResponse
        }
        self.provider = provider
        self.model = model
        self.tokens = tokens
        self.requests = requests
    }
}

struct AccountReportDay: Equatable, Codable, Sendable {
    static let maximumModels = 32

    let date: Date
    let tokens: Int
    let requests: Int?
    let costMicrocents: Int?
    let models: [AccountReportModelRow]

    init(
        date: Date,
        tokens: Int,
        requests: Int?,
        costMicrocents: Int?,
        models: [AccountReportModelRow],
        now: Date
    ) throws {
        let calendar = AccountUTCCalendar.gregorian
        let day = calendar.startOfDay(for: date)
        guard tokens >= 0, requests.map({ $0 >= 0 }) ?? true,
            costMicrocents.map({ $0 >= 0 }) ?? true,
            models.count <= Self.maximumModels,
            day <= calendar.startOfDay(for: now)
        else {
            throw QuotaFailure.invalidResponse
        }
        guard models.reduce(0, { $0 + $1.tokens }) == tokens else {
            throw QuotaFailure.invalidResponse
        }
        if let requests, models.allSatisfy({ $0.requests != nil }) {
            guard models.reduce(0, { $0 + ($1.requests ?? 0) }) == requests else {
                throw QuotaFailure.invalidResponse
            }
        }
        self.date = day
        self.tokens = tokens
        self.requests = requests
        self.costMicrocents = costMicrocents
        self.models = models
    }
}

struct AccountReportCycle: Equatable, Codable, Sendable {
    let start: Date
    let tokens: Int?
    let requests: Int?

    init(start: Date, tokens: Int?, requests: Int?) throws {
        guard tokens.map({ $0 >= 0 }) ?? true, requests.map({ $0 >= 0 }) ?? true else {
            throw QuotaFailure.invalidResponse
        }
        self.start = start
        self.tokens = tokens
        self.requests = requests
    }
}

enum AccountUTCCalendar {
    static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    static func startOfDay(_ date: Date) -> Date {
        Self.gregorian.startOfDay(for: date)
    }

    static func day(_ offset: Int, from date: Date) -> Date {
        Self.gregorian.date(
            byAdding: .day,
            value: offset,
            to: Self.startOfDay(date)
        ) ?? Self.startOfDay(date)
    }
}

struct AccountReportRange: Equatable {
    private enum Metrics {
        static let singleDay = 1
        static let sevenDayCount = 7
        static let sevenDayFirstOffset = -6
        static let thirtyDayCount = 30
        static let thirtyDayFirstOffset = -29
    }

    let firstDay: Date
    let dayCount: Int

    static func range(_ period: UsagePeriod, now: Date) -> Self? {
        switch period {
        case .today:
            Self(
                firstDay: AccountUTCCalendar.startOfDay(now),
                dayCount: Metrics.singleDay
            )

        case .sevenDays:
            Self(
                firstDay: AccountUTCCalendar.day(Metrics.sevenDayFirstOffset, from: now),
                dayCount: Metrics.sevenDayCount
            )

        case .thirtyDays:
            Self(
                firstDay: AccountUTCCalendar.day(Metrics.thirtyDayFirstOffset, from: now),
                dayCount: Metrics.thirtyDayCount
            )

        case .allTime:
            nil
        }
    }

    func contains(_ date: Date) -> Bool {
        let day = AccountUTCCalendar.startOfDay(date)
        guard let offset = AccountUTCCalendar.gregorian.dateComponents(
            [.day], from: self.firstDay, to: day
        ).day else {
            return false
        }
        return offset >= 0 && offset < self.dayCount
    }
}
