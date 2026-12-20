struct ProviderUsage: Identifiable, Equatable {
    let id: String
    let name: String
    let plan: String?
    let status: String?
    let checksEnabled: Bool
    let windows: [QuotaWindow]
    let subscriptionID: String

    init(
        id: String,
        name: String,
        plan: String?,
        status: String?,
        checksEnabled: Bool,
        windows: [QuotaWindow]
    ) {
        self.init(
            id: id,
            name: name,
            plan: plan,
            status: status,
            checksEnabled: checksEnabled,
            windows: windows,
            subscriptionID: id
        )
    }

    init(
        id: String,
        name: String,
        plan: String?,
        status: String?,
        checksEnabled: Bool,
        windows: [QuotaWindow],
        subscriptionID: String?
    ) {
        self.id = id
        self.name = name
        self.plan = plan
        self.status = status
        self.checksEnabled = checksEnabled
        self.windows = windows
        self.subscriptionID = subscriptionID ?? id
    }
}

struct ModelUsage: Identifiable, Equatable {
    let id: String
    let name: String
    let route: String
    let requests: Int
    let tokens: Int
}

struct PeriodUsage: Equatable {
    static let empty = Self(
        requests: 0,
        tokens: 0,
        dateRange: PeriodDataStatus.unavailable.fallbackText,
        rows: [],
        providers: [],
        requestsAvailable: false,
        tokensAvailable: false,
        isLowerBound: false,
        status: .unavailable,
        unavailableSources: []
    )

    let requests: Int
    let tokens: Int
    let dateRange: String
    let rows: [ModelUsage]
    let providers: [ProviderPeriodUsage]
    let requestsAvailable: Bool
    let tokensAvailable: Bool
    let isLowerBound: Bool
    let status: PeriodDataStatus
    let unavailableSources: [String]

    var presentedDateRange: String {
        switch self.status {
        case .loading, .unavailable:
            self.status.fallbackText

        case .complete, .empty, .partial:
            self.dateRange.isEmpty ? self.status.fallbackText : self.dateRange
        }
    }

    var displayedTokens: String {
        switch self.status {
        case .loading:
            return "…"

        case .unavailable:
            return "—"

        case .complete, .empty, .partial:
            break
        }
        guard self.tokensAvailable else {
            return "—"
        }
        let value = TokenFormatter.compact(self.tokens)
        return self.isLowerBound ? "≥\(value)" : value
    }

    var displayedRequests: String {
        if self.status == .loading {
            return "Loading request count…"
        }
        guard self.requestsAvailable else {
            return "Request count unavailable"
        }
        return "\(TokenFormatter.exact(self.requests)) requests"
    }

    var summaryTokensText: String {
        switch self.status {
        case .loading:
            return "Loading local token history…"

        case .unavailable:
            return "Local token history unavailable"

        case .complete, .empty, .partial:
            guard self.tokensAvailable else {
                return "Local token history unavailable"
            }
            let value = TokenFormatter.exact(self.tokens)
            return self.isLowerBound ? "≥\(value) tokens" : "\(value) tokens"
        }
    }

    var localStatusText: String {
        let gap =
            self.unavailableSources.isEmpty
            ? "" : " · Missing source: \(self.unavailableSources.joined(separator: ", "))"
        switch self.status {
        case .loading:
            return "Loading local history…"

        case .partial:
            return "Partial local history · Confirmed values are a lower bound\(gap)"

        case .unavailable:
            return "Local history unavailable\(gap)"

        case .empty:
            return "No recorded local usage"

        case .complete:
            return "Local sources · Input + output + cache"
        }
    }

    var overviewAccessibilityValue: String {
        let gapSuffix: String
        if self.unavailableSources.isEmpty {
            gapSuffix = ""
        } else {
            gapSuffix = ", missing source \(self.unavailableSources.joined(separator: ", "))"
        }
        switch self.status {
        case .loading:
            return "Loading local token history"

        case .unavailable:
            return "Local token history unavailable\(gapSuffix)"

        case .empty:
            return "\(TokenFormatter.exact(self.tokens)) tokens, no recorded local usage"

        case .partial:
            guard self.tokensAvailable else {
                return "Local token history unavailable, partial\(gapSuffix)"
            }
            if self.isLowerBound {
                return "At least \(TokenFormatter.exact(self.tokens)) tokens, partial\(gapSuffix)"
            }
            return "\(TokenFormatter.exact(self.tokens)) tokens, partial\(gapSuffix)"

        case .complete:
            return "\(TokenFormatter.exact(self.tokens)) tokens"
        }
    }

    init(requests: Int, tokens: Int, dateRange: String, rows: [ModelUsage]) {
        self.init(
            requests: requests,
            tokens: tokens,
            dateRange: dateRange,
            rows: rows,
            providers: []
        )
    }

    init(
        requests: Int,
        tokens: Int,
        dateRange: String,
        rows: [ModelUsage],
        providers: [ProviderPeriodUsage]
    ) {
        self.requests = requests
        self.tokens = tokens
        self.dateRange = dateRange
        self.rows = rows
        self.providers = providers
        self.requestsAvailable = true
        self.tokensAvailable = true
        self.isLowerBound = false
        self.status = .complete
        self.unavailableSources = []
    }

    init(
        requests: Int,
        tokens: Int,
        dateRange: String,
        rows: [ModelUsage],
        providers: [ProviderPeriodUsage],
        requestsAvailable: Bool,
        tokensAvailable: Bool,
        isLowerBound: Bool,
        status: PeriodDataStatus,
        unavailableSources: [String]
    ) {
        self.requests = requests
        self.tokens = tokens
        self.dateRange = dateRange
        self.rows = rows
        self.providers = providers
        self.requestsAvailable = requestsAvailable
        self.tokensAvailable = tokensAvailable
        self.isLowerBound = isLowerBound
        self.status = status
        self.unavailableSources = unavailableSources
    }
}

struct PeriodSnapshots: Equatable {
    static let empty = Self(
        today: .empty,
        sevenDays: .empty,
        thirtyDays: .empty,
        allTime: .empty
    )

    let today: PeriodUsage
    let sevenDays: PeriodUsage
    let thirtyDays: PeriodUsage
    let allTime: PeriodUsage

    var all: [PeriodUsage] {
        [self.today, self.sevenDays, self.thirtyDays, self.allTime]
    }

    var allGapNames: [String] {
        var names: [String] = []
        for usage in self.all {
            for source in usage.unavailableSources where !names.contains(source) {
                names.append(source)
            }
        }
        return names
    }

    var allUnavailable: Bool {
        self.all.allSatisfy { $0.status == .unavailable }
    }

    var allEmpty: Bool {
        self.all.allSatisfy { $0.status == .empty }
    }

    var headerFallback: String {
        if self.contains(where: { $0.status == .loading }) {
            return PeriodDataStatus.loading.fallbackText
        }
        if self.allUnavailable {
            return PeriodDataStatus.unavailable.fallbackText
        }
        if self.contains(where: { $0.status == .partial || $0.status == .unavailable }) {
            return PeriodDataStatus.partial.fallbackText
        }
        return (self.allEmpty ? PeriodDataStatus.empty : .complete).fallbackText
    }

    var overviewStatusText: String {
        if self.contains(where: { $0.status == .loading }) {
            return "Loading local history…"
        }
        let gaps = self.allGapNames
        if self.contains(where: { $0.status == .partial }) {
            if gaps.isEmpty {
                return "Partial local history · Confirmed values are lower bounds"
            }
            return "Partial local history · Missing source: \(gaps.joined(separator: ", "))"
        }
        if self.allUnavailable {
            return "Local token history unavailable"
        }
        if self.allEmpty {
            return "No recorded local usage"
        }
        return "Input + output + cache · Select a period for details"
    }

    func contains(where predicate: (PeriodUsage) -> Bool) -> Bool {
        self.all.contains(where: predicate)
    }

    func snapshot(for period: UsagePeriod) -> PeriodUsage {
        switch period {
        case .today:
            self.today

        case .sevenDays:
            self.sevenDays

        case .thirtyDays:
            self.thirtyDays

        case .allTime:
            self.allTime
        }
    }
}

struct DashboardSnapshot: Equatable {
    static let empty = Self(
        providers: [],
        periods: .empty,
        headerPhrases: [
            HeaderPhrase(id: "unavailable", text: PeriodDataStatus.unavailable.fallbackText)
        ],
        accountUpdated: nil
    )

    static var current: Self {
        #if DEBUG
            SyntheticDashboardConfiguration.isEnabled ? SyntheticDashboard.current : .empty
        #else
            .empty
        #endif
    }

    var presentationHeaderPhrases: [HeaderPhrase] {
        guard self.headerPhrases.isEmpty else {
            return self.headerPhrases
        }
        return self.periods.allUnavailable
            ? Self.empty.headerPhrases
            : [HeaderPhrase(id: "history-status", text: self.periods.headerFallback)]
    }

    let providers: [ProviderUsage]
    let periods: PeriodSnapshots
    let headerPhrases: [HeaderPhrase]
    let accountUpdated: String?
    let accountPeriods: AccountPeriodSnapshots

    init(
        providers: [ProviderUsage],
        periods: PeriodSnapshots,
        headerPhrases: [HeaderPhrase],
        accountUpdated: String?
    ) {
        self.init(
            providers: providers,
            periods: periods,
            headerPhrases: headerPhrases,
            accountUpdated: accountUpdated,
            accountPeriods: .empty
        )
    }

    init(
        providers: [ProviderUsage],
        periods: PeriodSnapshots,
        headerPhrases: [HeaderPhrase],
        accountUpdated: String?,
        accountPeriods: AccountPeriodSnapshots
    ) {
        self.providers = providers
        self.periods = periods
        self.headerPhrases = headerPhrases
        self.accountUpdated = accountUpdated
        self.accountPeriods = accountPeriods
    }
}
