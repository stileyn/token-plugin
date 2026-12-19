import Testing

@MainActor
struct StatisticsAccountStateTests {
    private let harness = StatisticsTestHarness()

    private var singleProviderFailure: AccountPeriodUsage {
        let base = SyntheticDashboard.snapshot.accountPeriods.today
        let failedCodex = AccountProviderReport(
            id: "codex",
            name: "Codex",
            kind: "Daily report",
            summary: "Report failed",
            detail: "Saved Codex report excluded from the confirmed total",
            updated: "Last successful retrieval Jan 11 UTC · Saved report excluded",
            limitsProviderID: "codex"
        )

        return AccountPeriodUsage(
            dateRange: base.dateRange,
            confirmedTokens: 600,
            isLowerBound: true,
            reportedRequests: 5,
            requestsArePartial: true,
            reportsReceived: 1,
            reportsEligible: 4,
            status: "Partial · 1 of 4 reports · Codex failed; saved Codex report excluded",
            providers: base.providers.map { report in
                report.id == "codex" ? failedCodex : report
            },
            rows: base.rows
        )
    }

    private var pendingAccountUsage: AccountPeriodUsage {
        AccountPeriodUsage(
            dateRange: "Jan 12, 2026",
            confirmedTokens: nil,
            isLowerBound: false,
            reportedRequests: nil,
            requestsArePartial: false,
            reportsReceived: 0,
            reportsEligible: 1,
            status: "Pending · Current UTC day report has not arrived",
            providers: [
                AccountProviderReport(
                    id: "codex",
                    name: "Codex",
                    kind: "Daily report",
                    summary: "Report pending",
                    detail: "Current UTC day pending · Not included in confirmed total",
                    updated: "Last successful retrieval Jan 12, 2026 at 09:55",
                    limitsProviderID: "codex"
                )
            ],
            rows: []
        )
    }

    private var loadingAccountUsage: AccountPeriodUsage {
        AccountPeriodUsage(
            dateRange: "Loading",
            confirmedTokens: nil,
            isLowerBound: false,
            reportedRequests: nil,
            requestsArePartial: false,
            reportsReceived: 0,
            reportsEligible: 0,
            status: "Loading account reports…",
            providers: [],
            rows: []
        )
    }

    @Test
    func cachedPendingDisabledLoadingAndLimitsOnlyStayDistinct() throws {
        let standard = SyntheticDashboard.snapshot.accountPeriods.today
        let cached = try #require(standard.providers.first { $0.id == "codex" })
        let openCode = try #require(standard.providers.first { $0.id == "opencode-go" })
        let kimi = try #require(standard.providers.first { $0.id == "kimi" })
        let pending = self.pendingAccountUsage
        let disabled = AccountPeriodSnapshots.empty.today
        let loading = self.loadingAccountUsage

        #expect(standard.status.contains("2 of 4"))
        #expect(!standard.status.localizedCaseInsensitiveContains("pending"))
        #expect(!standard.status.contains("Kimi"))
        #expect(cached.detail.contains("Cached report included"))
        #expect(cached.updated.contains("Covered Jan 12 UTC"))
        #expect(cached.updated.contains("Retrieved 10:29"))
        #expect(openCode.updated.contains("Covered Jan 12 UTC"))
        #expect(openCode.updated.contains("Retrieved 10:30"))
        #expect(kimi.kind == "Limits only")
        #expect(kimi.summary == "No token report")
        #expect(kimi.detail.contains("Limits only"))
        #expect(!kimi.detail.localizedCaseInsensitiveContains("pending"))
        #expect(!kimi.updated.localizedCaseInsensitiveContains("pending"))
        #expect(pending.status.contains("Pending"))
        #expect(pending.providers.first?.summary == "Report pending")
        #expect(pending.providers.first?.detail.contains("Not included") == true)
        #expect(disabled.status.contains("off"))
        #expect(disabled.providers.isEmpty)
        #expect(loading.status.contains("Loading"))
        #expect(loading.providers.isEmpty)
        #expect(
            Set([standard.status, pending.status, disabled.status, loading.status]).count == 4
        )
    }

    @Test
    func unavailableAccountTotalsStayDistinctFromExplicitZero() {
        let pending = self.pendingAccountUsage
        let standard = SyntheticDashboard.snapshot.accountPeriods.today
        let disabled = AccountPeriodSnapshots.empty.today
        let explicitZero = AccountPeriodUsage(
            dateRange: "Synthetic UTC day",
            confirmedTokens: 0,
            isLowerBound: false,
            reportedRequests: 0,
            requestsArePartial: false,
            reportsReceived: 1,
            reportsEligible: 1,
            status: "Complete",
            providers: [],
            rows: []
        )
        #expect(pending.displayedConfirmedTokens == "Confirmed token total unavailable")
        #expect(pending.displayedReportedRequests == "Request count unavailable")
        #expect(standard.displayedConfirmedTokens.hasPrefix("≥"))
        #expect(standard.displayedReportedRequests.contains("Partial"))
        #expect(explicitZero.displayedConfirmedTokens.hasPrefix("0 "))
        #expect(explicitZero.displayedReportedRequests.hasPrefix("0 "))
        #expect(disabled.displayedConfirmedTokens == "Confirmed token total unavailable")
    }

    @Test
    func accountStateFramesRemainDistinct() {
        let snapshot = SyntheticDashboard.snapshot
        let standardFrames = self.harness.frames(
            AccountStatisticsBody(
                usage: snapshot.accountPeriods.today,
                providers: snapshot.providers,
                quotaUpdated: snapshot.accountUpdated
            )
        )
        #expect(standardFrames["account-report-opencode-go"] != nil)
        #expect(standardFrames["account-report-codex"] != nil)
        #expect(standardFrames["account-report-command-code"] != nil)
        #expect(standardFrames["account-report-kimi"] != nil)

        let pendingFrames = self.harness.frames(
            AccountStatisticsBody(
                usage: self.pendingAccountUsage,
                providers: snapshot.providers,
                quotaUpdated: snapshot.accountUpdated
            )
        )
        #expect(pendingFrames["account-report-codex"] != nil)
        #expect(pendingFrames["account-report-codex-summary"] != nil)
        #expect(pendingFrames["account-report-codex-detail"] != nil)

        let disabledFrames = self.harness.frames(
            AccountStatisticsBody(
                usage: AccountPeriodSnapshots.empty.today,
                providers: [],
                quotaUpdated: nil
            )
        )
        #expect(disabledFrames["account-statistics-state"] != nil)
        #expect(disabledFrames["account-report-opencode-go"] == nil)

        let loadingFrames = self.harness.frames(
            AccountStatisticsBody(
                usage: self.loadingAccountUsage,
                providers: snapshot.providers,
                quotaUpdated: nil
            )
        )
        #expect(loadingFrames["account-statistics-state"] != nil)
        #expect(loadingFrames["account-report-opencode-go"] == nil)
    }

    @Test
    func singleProviderFailureKeepsOtherProviderUsable() throws {
        let failure = self.singleProviderFailure
        let base = SyntheticDashboard.snapshot.accountPeriods.today
        let baseOpenCode = try #require(base.providers.first { $0.id == "opencode-go" })
        let failedOpenCode = try #require(failure.providers.first { $0.id == "opencode-go" })
        let failedCodex = try #require(failure.providers.first { $0.id == "codex" })

        #expect(failure.confirmedTokens == 600)
        #expect(failure.isLowerBound)
        #expect(failure.reportsReceived == 1)
        #expect(failure.reportsEligible == 4)
        #expect(failedOpenCode == baseOpenCode)
        #expect(failedOpenCode.summary == "600 tokens · 5 requests")
        #expect(failedCodex.summary == "Report failed")
        #expect(failedCodex.detail.contains("excluded"))
        #expect(failedCodex.updated.contains("Saved report excluded"))
        #expect(failure.status.contains("failed"))
        #expect(failure.status.contains("excluded"))
        #expect(failure.rows == base.rows)
    }

    @Test
    func failedProviderCardStatesSavedExclusion() {
        let failure = self.singleProviderFailure
        let snapshot = SyntheticDashboard.snapshot
        let frames = self.harness.frames(
            AccountStatisticsBody(
                usage: failure,
                providers: snapshot.providers,
                quotaUpdated: snapshot.accountUpdated
            )
        )
        #expect(frames["account-report-opencode-go-summary"] != nil)
        #expect(frames["account-report-codex-summary"] != nil)
        #expect(frames["account-report-codex-detail"] != nil)
    }
}
