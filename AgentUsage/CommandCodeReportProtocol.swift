import Foundation

private struct CommandCodeReportSummary: Decodable {
    private enum CodingKeys: String, CodingKey {
        case basis = "periodBasis"
        case start = "periodStart"
        case tokens = "totalTokens"
        case requests = "totalCount"
        case accepted = "success"
    }

    let periodStart: CommandCodeQuotaDate?
    let tokens: Int?
    let requests: Int?

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if values.contains(.accepted), try values.decode(Bool.self, forKey: .accepted) != true {
            throw QuotaFailure.invalidResponse
        }
        let basis = try? values.decode(String.self, forKey: .basis)
        guard basis == "billing-period" else {
            throw QuotaFailure.unsupported
        }
        self.periodStart = try values.decodeIfPresent(CommandCodeQuotaDate.self, forKey: .start)
        self.tokens = try? values.decodeIfPresent(Int.self, forKey: .tokens)
        self.requests = try? values.decodeIfPresent(Int.self, forKey: .requests)
    }
}

private struct CommandCodeReportPayload: Decodable {
    private enum CodingKeys: String, CodingKey {
        case summary = "data"
        case accepted = "success"
    }

    let summary: CommandCodeReportSummary?

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if values.contains(.accepted), try values.decode(Bool.self, forKey: .accepted) != true {
            throw QuotaFailure.invalidResponse
        }
        self.summary = try values.decodeIfPresent(CommandCodeReportSummary.self, forKey: .summary)
    }
}

enum CommandCodeReportProtocol {
    static func reading(
        _ data: Data,
        identity: QuotaIdentity,
        observedAt: Date,
        now: Date
    ) throws -> AccountReportReading {
        guard let payload = try? JSONDecoder().decode(CommandCodeReportPayload.self, from: data),
            let summary = payload.summary
        else {
            throw QuotaFailure.invalidResponse
        }
        guard let start = summary.periodStart?.value, start <= observedAt else {
            throw QuotaFailure.invalidResponse
        }
        let cycle = try AccountReportCycle(
            start: start,
            tokens: summary.tokens,
            requests: summary.requests
        )
        return try AccountReportReading(
            identity: identity,
            observedAt: observedAt,
            days: [],
            lifetimeTokens: nil,
            cycle: cycle,
            now: now
        )
    }
}
