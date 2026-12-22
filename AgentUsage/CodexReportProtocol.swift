import Foundation

private struct CodexReportPayload: Decodable {
    struct Summary: Decodable {
        let lifetimeTokens: Int?
    }

    struct Bucket: Decodable {
        let startDate: String
        let tokens: Int
    }

    let summary: Summary?
    let dailyUsageBuckets: [Bucket]

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.summary = try values.decodeIfPresent(Summary.self, forKey: .summary)
        self.dailyUsageBuckets =
            (try? values.decodeIfPresent([Bucket].self, forKey: .buckets)) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case summary
        case buckets = "dailyUsageBuckets"
    }
}

enum CodexReportProtocol {
    static func reading(
        _ data: Data,
        identity: QuotaIdentity,
        observedAt: Date,
        now: Date
    ) throws -> AccountReportReading {
        guard let payload = try? JSONDecoder().decode(CodexReportPayload.self, from: data) else {
            throw QuotaFailure.invalidResponse
        }
        let days = try payload.dailyUsageBuckets.map { bucket in
            try Self.day(bucket.startDate, tokens: bucket.tokens, identity: identity, now: now)
        }
        return try AccountReportReading(
            identity: identity,
            observedAt: observedAt,
            days: days,
            lifetimeTokens: payload.summary?.lifetimeTokens,
            cycle: nil,
            now: now
        )
    }

    private static func day(
        _ value: String,
        tokens: Int,
        identity: QuotaIdentity,
        now: Date
    ) throws -> AccountReportDay {
        guard let date = Self.parse(value) else {
            throw QuotaFailure.invalidResponse
        }
        let model = try AccountReportModelRow(
            provider: identity.providerID,
            model: "codex",
            tokens: tokens,
            requests: nil
        )
        return try AccountReportDay(
            date: date,
            tokens: tokens,
            requests: nil,
            costMicrocents: nil,
            models: [model],
            now: now
        )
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
}
