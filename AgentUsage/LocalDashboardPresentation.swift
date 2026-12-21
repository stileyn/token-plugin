import Foundation

enum LocalDashboardPresentation {
    @MainActor
    static func initial(
        _ state: LocalHistorySourceState
    ) -> (reason: String, snapshot: DashboardSnapshot) {
        self.initial((state.sources, state.blockedSources))
    }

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
            ? "Local history is on."
            : issues.sorted().joined(separator: ", ") + "."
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

    static func snapshot(
        _ result: LocalHistoryPeriods,
        locale: Locale
    ) -> DashboardSnapshot {
        DashboardSnapshot(
            providers: [],
            periods: result.presentation,
            headerPhrases: self.headerPhrases(result, locale: locale),
            accountUpdated: nil
        )
    }

    private static func headerPhrases(
        _ result: LocalHistoryPeriods,
        locale: Locale
    ) -> [HeaderPhrase] {
        var phrases: [HeaderPhrase] = []
        if result.sevenDays.gaps.isEmpty, result.sevenDays.tokens > 0 {
            let tokens = TokenFormatter.exact(Int(result.sevenDays.tokens), locale: locale)
            phrases.append(
                HeaderPhrase(
                    id: "seven-day-tokens",
                    text: "\(tokens) \(result.sevenDays.tokens == 1 ? "token" : "tokens") in 7 days"
                )
            )
        }
        if result.today.gaps.isEmpty, result.today.tokens > 0 {
            let tokens = TokenFormatter.exact(Int(result.today.tokens), locale: locale)
            phrases.append(
                HeaderPhrase(
                    id: "today-tokens",
                    text: "\(tokens) \(result.today.tokens == 1 ? "token" : "tokens") today"
                )
            )
        }
        if let model = self.leadingModel(result.allTime) {
            phrases.append(HeaderPhrase(id: "top-model", text: "Mostly \(model)"))
        }
        if let day = result.sevenDays.busiestDay {
            let style = Date.FormatStyle(
                locale: locale,
                calendar: result.calendar,
                timeZone: result.calendar.timeZone
            )
            .weekday(.wide)
            phrases.append(
                HeaderPhrase(id: "busiest-weekday", text: "Busiest on \(day.formatted(style))")
            )
        }
        if result.today.gaps.isEmpty, let sessions = result.today.sessions, sessions > 0 {
            let count = TokenFormatter.exact(sessions, locale: locale)
            let text = "\(count) \(sessions == 1 ? "session" : "sessions") today"
            phrases.append(HeaderPhrase(id: "today-sessions", text: text))
        }
        return phrases
    }

    private static func leadingModel(_ allTime: LocalPeriodSummary) -> String? {
        guard allTime.gaps.isEmpty, allTime.tokens > 0 else {
            return nil
        }
        var names: Set<String> = []
        var best: LocalModelTotal?
        for model in allTime.models {
            guard let name = model.key.modelID, names.insert(name).inserted else {
                return nil
            }
            if let previous = best {
                let greater = model.tokens > previous.tokens
                let tied = model.tokens == previous.tokens && name < (previous.key.modelID ?? "")
                if greater || tied {
                    best = model
                }
            } else {
                best = model
            }
        }
        return best?.key.modelID
    }
}
