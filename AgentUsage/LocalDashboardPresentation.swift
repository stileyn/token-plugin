enum LocalDashboardPresentation {
    @MainActor
    static func initial(
        _ restored: (
            lists: [LocalHistorySource: LocalSourceList], blocked: [LocalHistorySource: String]
        )
    ) -> (reason: String, snapshot: DashboardSnapshot) {
        let stores = restored.lists.values.flatMap(\.stores)
        let enabled = stores.contains(where: \.isEnabled)
        let reason =
            stores.isEmpty
            ? (restored.blocked.values.min() ?? LocalHistoryCoordinator.setupMessage)
            : (enabled ? "Loading local history…" : "Local history is disabled")
        return (reason, self.unavailable(reason, loading: enabled))
    }

    static func status(issues: Set<String>) -> String {
        issues.isEmpty
            ? "Local history is on. Account access is off."
            : issues.sorted().joined(separator: ", ") + ". Account access is off."
    }

    static func unavailable(_ reason: String, loading: Bool) -> DashboardSnapshot {
        let usage = PeriodUsage(
            requests: 0,
            tokens: 0,
            dateRange: reason,
            rows: [],
            providers: [],
            requestsAvailable: false,
            tokensAvailable: false,
            isLowerBound: false,
            status: loading ? .loading : .unavailable,
            unavailableSources: loading ? [] : [reason]
        )
        let periods = PeriodSnapshots(
            today: usage,
            sevenDays: usage,
            thirtyDays: usage,
            allTime: usage
        )
        return DashboardSnapshot(
            providers: [],
            periods: periods,
            headerPhrases: [HeaderPhrase(id: "local-source", text: reason)],
            accountUpdated: nil
        )
    }

    static func snapshot(_ result: LocalHistoryPeriods) -> DashboardSnapshot {
        let periods = result.presentation
        var phrases: [HeaderPhrase] = []
        if result.today.gaps.isEmpty {
            let tokens = "\(TokenFormatter.exact(Int(result.today.tokens))) tokens today"
            phrases.append(HeaderPhrase(id: "today-tokens", text: tokens))
            if let sessions = result.today.sessions {
                let text = "\(sessions) sessions today"
                phrases.append(HeaderPhrase(id: "today-sessions", text: text))
            }
        }
        return DashboardSnapshot(
            providers: [],
            periods: periods,
            headerPhrases: phrases,
            accountUpdated: nil
        )
    }
}
