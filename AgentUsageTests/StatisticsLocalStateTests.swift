import Testing

@MainActor
struct StatisticsLocalStateTests {
    private let harness = StatisticsTestHarness()

    private var partialLocalUsage: PeriodUsage {
        PeriodUsage(
            requests: 0,
            tokens: 90,
            dateRange: "Jan 12, 2026",
            rows: [
                ModelUsage(
                    id: "model-confirmed-local",
                    name: "Model A",
                    route: "Command Code via OpenCode",
                    requests: 2,
                    tokens: 90
                )
            ],
            providers: [
                ProviderPeriodUsage(
                    id: "provider-command-code",
                    name: "Command Code",
                    source: "Local",
                    requests: 2,
                    tokens: 90
                )
            ],
            requestsAvailable: false,
            tokensAvailable: true,
            isLowerBound: true,
            status: .partial,
            unavailableSources: ["Kimi Code"]
        )
    }

    private var loadingLocalUsage: PeriodUsage {
        PeriodUsage(
            requests: 0,
            tokens: 0,
            dateRange: "Loading",
            rows: [
                ModelUsage(
                    id: "old-model-row",
                    name: "Old model",
                    route: "Old route",
                    requests: 9,
                    tokens: 900
                )
            ],
            providers: [
                ProviderPeriodUsage(
                    id: "old-provider",
                    name: "Old provider",
                    source: "Local",
                    requests: 9,
                    tokens: 900
                )
            ],
            requestsAvailable: false,
            tokensAvailable: false,
            isLowerBound: false,
            status: .loading,
            unavailableSources: []
        )
    }

    private var unavailableLocalUsage: PeriodUsage {
        PeriodUsage(
            requests: 0,
            tokens: 0,
            dateRange: "No activity",
            rows: [
                ModelUsage(
                    id: "old-model-row",
                    name: "Old model",
                    route: "Old route",
                    requests: 9,
                    tokens: 900
                )
            ],
            providers: [
                ProviderPeriodUsage(
                    id: "old-provider",
                    name: "Old provider",
                    source: "Local",
                    requests: 9,
                    tokens: 900
                )
            ],
            requestsAvailable: false,
            tokensAvailable: false,
            isLowerBound: false,
            status: .unavailable,
            unavailableSources: []
        )
    }

    private var emptyLocalUsage: PeriodUsage {
        PeriodUsage(
            requests: 0,
            tokens: 0,
            dateRange: "Jan 12, 2026",
            rows: [
                ModelUsage(
                    id: "old-model-row",
                    name: "Old model",
                    route: "Old route",
                    requests: 9,
                    tokens: 900
                )
            ],
            providers: [
                ProviderPeriodUsage(
                    id: "old-provider",
                    name: "Old provider",
                    source: "Local",
                    requests: 9,
                    tokens: 900
                )
            ],
            requestsAvailable: true,
            tokensAvailable: true,
            isLowerBound: false,
            status: .empty,
            unavailableSources: []
        )
    }

    @Test
    func partialLocalUsageShowsTheNamedGapAndLowerBoundOnBothSurfaces() {
        let partial = self.partialLocalUsage
        #expect(partial.displayedTokens == "≥90")
        #expect(partial.summaryTokensText == "≥90 tokens")
        #expect(partial.displayedRequests == "Request count unavailable")
        #expect(partial.overviewAccessibilityValue.contains("At least 90 tokens"))
        #expect(partial.overviewAccessibilityValue.contains("missing source Kimi Code"))
        #expect(partial.localStatusText.contains("Partial local history"))
        #expect(partial.localStatusText.contains("Missing source: Kimi Code"))
        #expect(partial.providers.first?.requests == 2)
        #expect(partial.rows.first?.tokens == 90)

        let periods = PeriodSnapshots(
            today: partial,
            sevenDays: partial,
            thirtyDays: partial,
            allTime: partial
        )
        #expect(periods.overviewStatusText.contains("Missing source: Kimi Code"))
        let localFrames = self.harness.frames(LocalStatisticsBody(usage: partial))
        for id in [
            "local-statistics-body",
            "local-statistics-state",
            "provider-command-code-row",
            "model-confirmed-local-row",
        ] {
            #expect(localFrames[id] != nil)
        }
        let overviewFrames = self.harness.frames(
            OverviewPeriodsView(periods: periods) { period, _ in
                Issue.record("Unexpected open \(period)")
            }
        )
        #expect(overviewFrames["overview-detail-hint"] != nil)
    }

    @Test
    func localStatisticsSummaryRendersTheAvailableTotals() {
        let partial = self.partialLocalUsage
        let snapshot = DashboardSnapshot(
            providers: SyntheticDashboard.snapshot.providers,
            periods: PeriodSnapshots(
                today: partial,
                sevenDays: partial,
                thirtyDays: partial,
                allTime: partial
            ),
            headerPhrases: SyntheticDashboard.snapshot.headerPhrases,
            accountUpdated: SyntheticDashboard.snapshot.accountUpdated
        )
        let frames = self.harness.frames(
            UsageStatisticsView(
                snapshot: snapshot,
                selection: DashboardSelection(),
                onBack: { Issue.record("Unexpected back") },
                onClose: { Issue.record("Unexpected close") },
                onScope: { scope in Issue.record("Unexpected scope \(scope)") },
                onPeriod: { period in Issue.record("Unexpected period \(period)") },
                onRefresh: { Issue.record("Unexpected refresh") }
            )
        )
        #expect(frames["statistics-total-tokens"] != nil)
        #expect(frames["statistics-total-requests"] != nil)
        #expect(frames["local-statistics-status"] != nil)
    }

    @Test
    func loadingLocalUsageIsDistinctAndClearsStaleRows() {
        let loading = self.loadingLocalUsage
        #expect(loading.displayedTokens == "…")
        #expect(loading.summaryTokensText == "Loading local token history…")
        #expect(loading.displayedRequests == "Loading request count…")
        #expect(loading.overviewAccessibilityValue == "Loading local token history")
        #expect(loading.localStatusText == "Loading local history…")
        let frames = self.harness.frames(LocalStatisticsBody(usage: loading))
        #expect(frames["local-statistics-state"] != nil)
        #expect(frames["old-model-row-row"] == nil)
        #expect(frames["old-provider-row"] == nil)
        let periods = PeriodSnapshots(
            today: loading,
            sevenDays: .empty,
            thirtyDays: .empty,
            allTime: .empty
        )
        #expect(periods.overviewStatusText == "Loading local history…")
    }

    @Test
    func unavailableLocalUsageIsDistinctFromLoadingAndZero() {
        let unavailable = self.unavailableLocalUsage
        #expect(unavailable.displayedTokens == "—")
        #expect(unavailable.summaryTokensText == "Local token history unavailable")
        #expect(unavailable.overviewAccessibilityValue == "Local token history unavailable")
        #expect(unavailable.localStatusText == "Local history unavailable")
        let frames = self.harness.frames(LocalStatisticsBody(usage: unavailable))
        #expect(frames["local-statistics-state"] != nil)
        #expect(frames["old-model-row-row"] == nil)
        let periods = PeriodSnapshots(
            today: unavailable,
            sevenDays: unavailable,
            thirtyDays: unavailable,
            allTime: unavailable
        )
        #expect(periods.overviewStatusText == "Local token history unavailable")
    }

    @Test
    func knownEmptyLocalUsageShowsZeroAndClearsOldRows() {
        let empty = self.emptyLocalUsage
        #expect(empty.displayedTokens == "0")
        #expect(empty.summaryTokensText == "0 tokens")
        #expect(empty.displayedRequests == "0 requests")
        #expect(empty.overviewAccessibilityValue == "0 tokens, no recorded local usage")
        #expect(empty.localStatusText == "No recorded local usage")
        let frames = self.harness.frames(LocalStatisticsBody(usage: empty))
        #expect(frames["local-statistics-state"] != nil)
        #expect(frames["old-model-row-row"] == nil)
        #expect(frames["old-provider-row"] == nil)
    }
}
