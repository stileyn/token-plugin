import Foundation

struct LocalModelKey: Hashable, Sendable {
    let provider: LocalProvider
    let client: RecordingClient
    let modelID: String?

    var stableID: String {
        let fields = [
            self.provider.stableID, self.client.rawValue,
            self.modelID.map { "known:\($0)" } ?? "unknown",
        ]
        return fields.map { "\($0.utf8.count):\($0)" }.joined()
    }

    var route: String {
        self.client == .openCode ? "\(self.provider.name) via OpenCode" : self.client.rawValue
    }
}

struct LocalPeriodSummary: Equatable, Sendable {
    let requests: Int64
    let tokens: Int64
    let sessions: Int?
    let busiestDay: Date?
    let rangeStart: Date?
    let rangeEnd: Date
    let models: [LocalModelTotal]
    let providers: [LocalProviderTotal]
    let gaps: [String]

    var status: PeriodDataStatus {
        self.gaps.isEmpty ? (self.requests == 0 ? .empty : .complete) : .partial
    }

    func presentation(calendar: Calendar) -> PeriodUsage {
        self.presentation(calendar: calendar, locale: .current)
    }

    func presentation(calendar: Calendar, locale: Locale) -> PeriodUsage {
        let range: String
        if let rangeStart {
            let style = Date.FormatStyle(
                date: .abbreviated,
                time: .omitted,
                locale: locale,
                calendar: calendar,
                timeZone: calendar.timeZone
            )
            range = "\(rangeStart.formatted(style)) – \(self.rangeEnd.formatted(style))"
        } else {
            range = self.status.fallbackText
        }
        return PeriodUsage(
            requests: Int(self.requests),
            tokens: Int(self.tokens),
            dateRange: range,
            rows: self.models.map { row in
                ModelUsage(
                    id: row.key.stableID,
                    name: row.key.modelID ?? "Unknown model",
                    route: row.key.route,
                    requests: Int(row.requests),
                    tokens: Int(row.tokens)
                )
            },
            providers: self.providers.map { row in
                ProviderPeriodUsage(
                    id: row.provider.stableID,
                    name: row.provider.name,
                    source: "Local",
                    requests: Int(row.requests),
                    tokens: Int(row.tokens)
                )
            },
            requestsAvailable: self.gaps.isEmpty,
            tokensAvailable: self.gaps.isEmpty || self.tokens > 0,
            isLowerBound: !self.gaps.isEmpty && self.tokens > 0,
            status: self.status,
            unavailableSources: self.gaps
        )
    }
}

struct LocalModelTotal: Equatable, Sendable {
    let key: LocalModelKey
    let requests: Int64
    let tokens: Int64
}

struct LocalProviderTotal: Equatable, Sendable {
    let provider: LocalProvider
    let requests: Int64
    let tokens: Int64
}

struct LocalHistoryAggregation {
    private struct SessionKey: Hashable {
        let client: RecordingClient
        let id: String
    }

    private static let sevenDayOffset = -6
    private static let thirtyDayOffset = -29

    let calendar: Calendar
    let now: Date
    let mapping: LocalProviderMapping

    func summarize(
        _ records: [LocalUsageRecord],
        period: UsagePeriod,
        sourceGaps: [String]
    ) throws -> LocalPeriodSummary {
        let resolved = self.resolve(records, gaps: sourceGaps)
        let start = self.start(of: period)
        let current = resolved.records.filter { record in
            guard let date = record.timestamp, date <= self.now else {
                return false
            }
            return start.map { date >= $0 } ?? true
        }
        let models = try self.modelTotals(current)
        let providers = try self.providerTotals(models)
        let sessions = Set(
            current.map { SessionKey(client: $0.identity.client, id: $0.identity.sessionID) }
        )
        return LocalPeriodSummary(
            requests: Int64(current.count),
            tokens: try LocalTokenUsage.checkedSum(current.map(\.tokens.total)),
            sessions: resolved.gaps.isEmpty ? sessions.count : nil,
            busiestDay: period == .sevenDays && resolved.gaps.isEmpty
                ? try self.busiestDay(current) : nil,
            rangeStart: start ?? current.compactMap(\.timestamp).min(),
            rangeEnd: self.now,
            models: models,
            providers: providers,
            gaps: resolved.gaps
        )
    }

    private func busiestDay(_ current: [LocalUsageRecord]) throws -> Date? {
        let grouped = Dictionary(grouping: current) { record in
            self.calendar.startOfDay(for: record.timestamp ?? self.now)
        }
        let totals = try grouped.map { date, values in
            (date: date, tokens: try LocalTokenUsage.checkedSum(values.map(\.tokens.total)))
        }
        return totals.min { first, second in
            first.tokens != second.tokens ? first.tokens > second.tokens : first.date < second.date
        }?.date
    }

    func start(of period: UsagePeriod) -> Date? {
        let today = self.calendar.startOfDay(for: self.now)
        switch period {
        case .today:
            return today

        case .sevenDays:
            return self.calendar.date(byAdding: .day, value: Self.sevenDayOffset, to: today)

        case .thirtyDays:
            return self.calendar.date(byAdding: .day, value: Self.thirtyDayOffset, to: today)

        case .allTime:
            return nil
        }
    }

    private func modelTotals(_ current: [LocalUsageRecord]) throws -> [LocalModelTotal] {
        let grouped = Dictionary(grouping: current) { record in
            LocalModelKey(
                provider: self.mapping.provider(
                    for: record.providerID,
                    client: record.identity.client
                ),
                client: record.identity.client,
                modelID: record.modelID.flatMap { $0.isEmpty ? nil : $0 }
            )
        }
        let totals = try grouped.map { key, values in
            LocalModelTotal(
                key: key,
                requests: Int64(values.count),
                tokens: try LocalTokenUsage.checkedSum(values.map(\.tokens.total))
            )
        }
        return totals.sorted { first, second in
            first.tokens != second.tokens
                ? first.tokens > second.tokens
                : (
                    first.key.provider.id, first.key.modelID ?? "", first.key.client.rawValue,
                    first.key.provider.stableID
                ) < (
                    second.key.provider.id, second.key.modelID ?? "", second.key.client.rawValue,
                    second.key.provider.stableID
                )
        }
    }

    private func providerTotals(_ models: [LocalModelTotal]) throws -> [LocalProviderTotal] {
        let grouped = Dictionary(grouping: models) { $0.key.provider }
        let totals = try grouped.map { key, rows in
            LocalProviderTotal(
                provider: key,
                requests: try LocalTokenUsage.checkedSum(rows.map(\.requests)),
                tokens: try LocalTokenUsage.checkedSum(rows.map(\.tokens))
            )
        }
        return totals.sorted { first, second in
            first.tokens != second.tokens
                ? first.tokens > second.tokens
                : (first.provider.id, first.provider.stableID) < (
                    second.provider.id, second.provider.stableID
                )
        }
    }

    private func resolve(
        _ records: [LocalUsageRecord],
        gaps: [String]
    ) -> (records: [LocalUsageRecord], gaps: [String]) {
        var issues = Set(gaps)
        let groups = Dictionary(grouping: records, by: \.identity)
        let resolved = groups.values.compactMap { candidates -> LocalUsageRecord? in
            guard let first = candidates.first else {
                return nil
            }
            guard candidates.allSatisfy({ $0 == first }) else {
                issues.insert("Conflicting response identity")
                return nil
            }
            guard first.countsAsRequest else {
                return nil
            }
            guard first.timestamp?.timeIntervalSince1970.isFinite == true else {
                issues.insert("Missing response date")
                return nil
            }
            return first
        }
        return (resolved, issues.sorted())
    }
}
