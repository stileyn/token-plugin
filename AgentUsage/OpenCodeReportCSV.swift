import Foundation

enum OpenCodeReportCSV {
    static let columns = [
        "date", "provider", "model", "requests", "input_tokens", "output_tokens",
        "cache_read_tokens", "cache_write_5m_tokens", "cache_write_1h_tokens", "cost_microcents",
    ]

    private enum Column {
        static let date = 0
        static let provider = 1
        static let model = 2
        static let requests = 3
        static let input = 4
        static let output = 5
        static let cacheRead = 6
        static let cacheWriteShort = 7
        static let cacheWriteLong = 8
        static let cost = 9
    }

    static func reading(
        _ data: Data,
        identity: QuotaIdentity,
        observedAt: Date,
        now: Date
    ) throws -> AccountReportReading {
        guard let text = String(data: data, encoding: .utf8) else {
            throw QuotaFailure.invalidResponse
        }
        let grouped = try Self.grouped(Self.entries(text))
        let days = try Self.days(grouped, now: now)
        return try AccountReportReading(
            identity: identity,
            observedAt: observedAt,
            days: days,
            lifetimeTokens: nil,
            cycle: nil,
            now: now
        )
    }

    private static func entries(_ text: String) throws -> [Entry] {
        var lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard let header = lines.first?.split(separator: ",").map(String.init),
            header == Self.columns
        else {
            throw QuotaFailure.invalidResponse
        }
        lines.removeFirst()
        return try lines.map { line in
            let values = line.split(separator: ",").map(String.init)
            guard values.count == Self.columns.count else {
                throw QuotaFailure.invalidResponse
            }
            return try Self.entry(values)
        }
    }

    private static func entry(_ values: [String]) throws -> Entry {
        guard let date = Self.parse(values[Column.date]),
            let input = Self.count(values[Column.input]),
            let output = Self.count(values[Column.output]),
            let cacheRead = Self.count(values[Column.cacheRead]),
            let cacheWriteShort = Self.count(values[Column.cacheWriteShort]),
            let cacheWriteLong = Self.count(values[Column.cacheWriteLong])
        else {
            throw QuotaFailure.invalidResponse
        }
        return Entry(
            date: date,
            provider: values[Column.provider],
            model: values[Column.model],
            tokens: input + output + cacheRead + cacheWriteShort + cacheWriteLong,
            requests: Self.count(values[Column.requests]),
            cost: Self.count(values[Column.cost])
        )
    }

    private static func grouped(_ entries: [Entry]) throws -> [Date: [Entry]] {
        var seen: Set<String> = []
        var grouped: [Date: [Entry]] = [:]
        for entry in entries {
            let identity = entry.provider + "\u{1F}" + entry.model + "\u{1F}" + Self.key(entry.date)
            guard seen.insert(identity).inserted else {
                throw QuotaFailure.invalidResponse
            }
            grouped[entry.date, default: []].append(entry)
        }
        return grouped
    }

    private static func days(
        _ grouped: [Date: [Entry]],
        now: Date
    ) throws -> [AccountReportDay] {
        try grouped.sorted(by: { $0.key < $1.key }).map { date, entries in
            let models = try entries.map { entry in
                try AccountReportModelRow(
                    provider: entry.provider,
                    model: entry.model,
                    tokens: entry.tokens,
                    requests: entry.requests
                )
            }
            let requests = entries.allSatisfy { $0.requests != nil }
                ? entries.reduce(0) { $0 + ($1.requests ?? 0) } : nil
            let costs = entries.compactMap(\.cost)
            return try AccountReportDay(
                date: date,
                tokens: models.reduce(0) { $0 + $1.tokens },
                requests: requests,
                costMicrocents: costs.isEmpty ? nil : costs.reduce(0, +),
                models: models,
                now: now
            )
        }
    }

    private static func key(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = AccountUTCCalendar.gregorian
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func count(_ value: String) -> Int? {
        guard !value.isEmpty, let parsed = Int(value), parsed >= 0 else {
            return nil
        }
        return parsed
    }

    private static func parse(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = AccountUTCCalendar.gregorian
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.isLenient = false
        formatter.dateFormat = "yyyy-MM-dd"
        guard let parsed = formatter.date(from: value) else {
            return nil
        }
        return formatter.string(from: parsed) == value
            ? AccountUTCCalendar.startOfDay(parsed) : nil
    }

    struct Entry {
        let date: Date
        let provider: String
        let model: String
        let tokens: Int
        let requests: Int?
        let cost: Int?
    }
}
