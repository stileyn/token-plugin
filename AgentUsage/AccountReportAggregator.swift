import Foundation

struct AccountReportAggregator {
    private let now: Date
    private let sources: [(state: QuotaConnectionState, cache: AccountReportCache?)]

    init(now: Date, sources: [(state: QuotaConnectionState, cache: AccountReportCache?)]) {
        self.now = now
        self.sources = sources
    }

    func snapshots() -> AccountPeriodSnapshots {
        AccountPeriodSnapshots(
            today: self.usage(for: .today),
            sevenDays: self.usage(for: .sevenDays),
            thirtyDays: self.usage(for: .thirtyDays),
            allTime: self.allTime()
        )
    }
}

struct AccountReportContribution {
    let tokens: Int?
    let requests: Int?
    let requestsPartial: Bool
    let incomplete: Bool
    let models: [AccountReportModelRow]
}

private extension AccountReportAggregator {
    var eligibleCount: Int { self.sources.count }

    var off: Bool {
        self.sources.contains { !$0.state.isReportsEnabled }
    }

    func usage(for period: UsagePeriod) -> AccountPeriodUsage {
        guard let range = AccountReportRange.range(period, now: self.now) else {
            return self.allTime()
        }
        let contributions = self.contributions { $0.days.filter { range.contains($0.date) } }
        let covered = contributions.filter { $0.tokens != nil }
        let total = covered.reduce(0) { $0 + ($1.tokens ?? 0) }
        let lowerBound = total > 0 && contributions.contains(where: \.incomplete)
        let requests = self.requests(in: contributions)
        return AccountPeriodUsage(
            dateRange: Self.rangeText(range),
            confirmedTokens: covered.isEmpty ? nil : total,
            isLowerBound: lowerBound,
            reportedRequests: requests.value,
            requestsArePartial: requests.partial,
            reportsReceived: covered.count,
            reportsEligible: self.eligibleCount,
            status: self.status(covered: covered),
            providers: self.cards(),
            rows: self.rows(contributions.flatMap(\.models))
        )
    }

    func allTime() -> AccountPeriodUsage {
        var seen: Set<QuotaIdentity> = []
        let lifetimes = self.sources
            .sorted(by: { $0.state.id.uuidString < $1.state.id.uuidString })
            .compactMap { source -> AccountReportContribution? in
                guard let identity = source.state.connection.verifiedIdentity,
                    let cache = source.cache, cache.lifetimeTokens != nil,
                    seen.insert(identity).inserted
                else {
                    return nil
                }
                return self.contribution(for: cache.days)
            }
        let total = lifetimes.reduce(0) { $0 + ($1.tokens ?? 0) }
        let requests = self.requests(in: lifetimes)
        return AccountPeriodUsage(
            dateRange: self.extent().map { "Saved report history · \($0)" } ?? "No account reports",
            confirmedTokens: lifetimes.isEmpty ? nil : total,
            isLowerBound: !lifetimes.isEmpty && lifetimes.count < self.eligibleCount,
            reportedRequests: requests.value,
            requestsArePartial: requests.partial,
            reportsReceived: lifetimes.count,
            reportsEligible: self.eligibleCount,
            status: lifetimes.isEmpty
                ? "No verified lifetime report is available."
                : "Saved lifetime reports · \(lifetimes.count) of \(self.eligibleCount) accounts",
            providers: self.cards(),
            rows: self.rows(lifetimes.flatMap(\.models))
        )
    }

    func contributions(
        _ select: (AccountReportCache) -> [AccountReportDay]
    ) -> [AccountReportContribution] {
        var seen: Set<QuotaIdentity> = []
        var result: [AccountReportContribution] = []
        for source in self.sources.sorted(by: { $0.state.id.uuidString < $1.state.id.uuidString }) {
            guard let identity = source.state.connection.verifiedIdentity else {
                continue
            }
            guard seen.insert(identity).inserted else {
                continue
            }
            result.append(self.contribution(for: source.cache.map(select) ?? []))
        }
        return result
    }

    func contribution(for days: [AccountReportDay]) -> AccountReportContribution {
        let tokens = days.isEmpty ? nil : days.reduce(0) { $0 + $1.tokens }
        let suppliesRequests = !days.isEmpty && days.allSatisfy { $0.requests != nil }
        let requests = suppliesRequests ? days.reduce(0) { $0 + ($1.requests ?? 0) } : nil
        let partial = !days.isEmpty && !suppliesRequests
        let covered = Set(days.map(\.date))
        let incomplete = !days.isEmpty && !Self.expectedDays(now: self.now).allSatisfy {
            covered.contains($0)
        }
        return AccountReportContribution(
            tokens: tokens,
            requests: requests,
            requestsPartial: partial,
            incomplete: incomplete,
            models: days.flatMap(\.models)
        )
    }

    func requests(in contributions: [AccountReportContribution]) -> (value: Int?, partial: Bool) {
        let supplying = contributions.filter { $0.requests != nil }
        guard !supplying.isEmpty else {
            return (nil, false)
        }
        let total = supplying.reduce(0) { $0 + ($1.requests ?? 0) }
        let partial = supplying.contains(where: \.requestsPartial)
            || supplying.count < contributions.count
        return (total, partial)
    }

    func rows(_ models: [AccountReportModelRow]) -> [ModelUsage] {
        var merged: [String: ModelUsage] = [:]
        for model in models {
            let id = model.provider + "/" + model.model
            let existing = merged[id]
            merged[id] = ModelUsage(
                id: "account-model-" + id,
                name: model.model,
                route: model.provider,
                requests: (existing?.requests ?? 0) + (model.requests ?? 0),
                tokens: (existing?.tokens ?? 0) + model.tokens
            )
        }
        return merged.values.sorted { $0.name < $1.name }
    }

    static func expectedDays(now: Date) -> [Date] {
        guard let today = AccountReportRange.range(.today, now: now) else {
            return []
        }
        return (0..<today.dayCount).compactMap { offset in
            AccountUTCCalendar.gregorian.date(
                byAdding: .day,
                value: -offset,
                to: today.firstDay
            )
        }
    }
}



private extension AccountReportAggregator {
    enum Metrics {
        static let microcentsPerDollar = 100_000_000.0
    }

    var sourcesSorted: [(state: QuotaConnectionState, cache: AccountReportCache?)] {
        self.sources.sorted(by: { $0.state.id.uuidString < $1.state.id.uuidString })
    }

    func cards() -> [AccountProviderReport] {
        self.sourcesSorted.map { source in
            AccountProviderReport(
                id: source.state.id.uuidString,
                name: source.state.connection.name,
                kind: self.kind(source),
                summary: self.summary(source),
                detail: self.detail(source),
                updated: self.updated(source),
                limitsProviderID: source.state.subscriptionID
            )
        }
    }

    func kind(_ source: (state: QuotaConnectionState, cache: AccountReportCache?)) -> String {
        if !source.state.isReportsEnabled {
            return "Off"
        }
        if let cache = source.cache {
            if cache.cycle != nil, cache.days.isEmpty {
                return "Billing cycle"
            }
            return "Daily report"
        }
        return Self.isKimi(source) ? "Limits only" : "Unavailable"
    }

    func summary(_ source: (state: QuotaConnectionState, cache: AccountReportCache?)) -> String {
        if !source.state.isReportsEnabled {
            return "Account reports off"
        }
        if let cycle = source.cache?.cycle, source.cache?.days.isEmpty == true {
            let parts = [cycle.tokens, cycle.requests].compactMap { count -> String? in
                count.map(TokenFormatter.exact)
            }
            return parts.isEmpty ? "Cycle usage unavailable" : parts.joined(separator: " · ")
        }
        guard let contribution = self.periodContribution(source), let tokens = contribution.tokens
        else {
            return "No calendar report"
        }
        let base = TokenFormatter.exact(tokens) + " tokens"
        guard let requests = contribution.requests else {
            return base
        }
        return base + " · " + TokenFormatter.exact(requests) + " requests"
    }

    func detail(_ source: (state: QuotaConnectionState, cache: AccountReportCache?)) -> String {
        if !source.state.isReportsEnabled {
            return "Enable reports in Settings to collect this provider's account usage."
        }
        let days = source.cache?.days ?? []
        if let cost = self.cost(days) {
            return "Reported $"
                + String(format: "%.2f", Double(cost) / Metrics.microcentsPerDollar)
                + " · Selected UTC period"
        }
        if days.isEmpty, source.cache?.cycle == nil {
            return Self.isKimi(source)
                ? "Limits only · No calendar report supplied"
                : "No report has been retrieved for this connection yet."
        }
        return "Requests and models unavailable from this report"
    }

    func updated(_ source: (state: QuotaConnectionState, cache: AccountReportCache?)) -> String {
        guard let cache = source.cache else {
            return source.state.isReportsEnabled ? "Report pending" : "Reports off"
        }
        let formatter = DateFormatter()
        formatter.calendar = AccountUTCCalendar.gregorian
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        let retrieval = cache.lastRetrieval.formatted(date: .omitted, time: .shortened)
        guard let last = source.cache?.days.last else {
            return "Retrieved \(retrieval)"
        }
        return "Covered through \(formatter.string(from: last.date)) UTC · Retrieved \(retrieval)"
    }

    func status(covered: [AccountReportContribution]) -> String {
        if self.eligibleCount == 0 {
            return "No visible provider accounts are configured."
        }
        if covered.isEmpty {
            return self.off
                ? "No account report covers the selected UTC period."
                : "No account report covers the selected UTC period yet."
        }
        let base = "Partial · \(covered.count) of \(self.eligibleCount) reports"
        guard covered.contains(where: \.incomplete) else {
            return base
        }
        return base + " · Covered days are incomplete"
    }

    func extent() -> String? {
        let dates = self.sourcesSorted.flatMap { source in
            [source.cache?.days.first?.date, source.cache?.days.last?.date].compactMap { $0 }
        }
        guard let first = dates.min(), let last = dates.max() else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.calendar = AccountUTCCalendar.gregorian
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d, yyyy"
        if first == last {
            return formatter.string(from: first)
        }
        return formatter.string(from: first) + " – " + formatter.string(from: last)
    }

    func cost(_ days: [AccountReportDay]) -> Int? {
        guard !days.isEmpty, days.allSatisfy({ $0.costMicrocents != nil }) else {
            return nil
        }
        return days.reduce(0) { $0 + ($1.costMicrocents ?? 0) }
    }

    func periodContribution(
        _ source: (state: QuotaConnectionState, cache: AccountReportCache?)
    ) -> AccountReportContribution? {
        guard let cache = source.cache, !cache.days.isEmpty else {
            return nil
        }
        return self.contribution(for: cache.days)
    }

    static func isKimi(
        _ source: (state: QuotaConnectionState, cache: AccountReportCache?)
    ) -> Bool {
        let kind = source.state.connection.apiBinding?.kind
        return kind == .kimiChina || kind == .kimiInternational
    }

    static func rangeText(_ range: AccountReportRange) -> String {
        let formatter = DateFormatter()
        formatter.calendar = AccountUTCCalendar.gregorian
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        guard range.dayCount > 1 else {
            return formatter.string(from: range.firstDay)
        }
        let last = AccountUTCCalendar.day(range.dayCount - 1, from: range.firstDay)
        let first = formatter.string(from: range.firstDay)
        formatter.dateFormat = "MMM d, yyyy"
        return first + " – " + formatter.string(from: last)
    }
}
