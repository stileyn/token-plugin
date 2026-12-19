import Testing

@MainActor
struct StatisticsAccountCoverageTests {
    private let harness = StatisticsTestHarness()

    private var codexThroughYesterday: AccountPeriodSnapshots {
        let standard = SyntheticDashboard.snapshot.accountPeriods
        return AccountPeriodSnapshots(
            today: self.stalePeriod(standard.today, includeCodex: false),
            sevenDays: self.stalePeriod(standard.sevenDays, includeCodex: true),
            thirtyDays: self.stalePeriod(standard.thirtyDays, includeCodex: true),
            allTime: self.stalePeriod(standard.allTime, includeCodex: true)
        )
    }

    private func staleCodexCard(
        included: Bool,
        summary: String
    ) -> AccountProviderReport {
        AccountProviderReport(
            id: "codex",
            name: "Codex",
            kind: "Daily report",
            summary: included ? summary : "Report pending",
            detail: included
                ? "Cached report included · Coverage ends Jan 11 UTC"
                : "Jan 12 report pending · Saved report excluded from Today",
            updated: "Covered through Jan 11 UTC · Retrieved 10:29",
            limitsProviderID: "codex"
        )
    }

    private func stalePeriod(
        _ base: AccountPeriodUsage,
        includeCodex: Bool
    ) -> AccountPeriodUsage {
        let codex = base.providers.first { $0.id == "codex" }
        let providers = base.providers.map { report in
            report.id == "codex"
                ? self.staleCodexCard(
                    included: includeCodex,
                    summary: codex?.summary ?? "Cached report"
                )
                : report
        }
        return AccountPeriodUsage(
            dateRange: base.dateRange,
            confirmedTokens: includeCodex ? base.confirmedTokens : 600,
            isLowerBound: true,
            reportedRequests: base.reportedRequests,
            requestsArePartial: true,
            reportsReceived: includeCodex ? 2 : 1,
            reportsEligible: 4,
            status: includeCodex
                ? "Partial · 2 of 4 reports · Codex covered through Jan 11 UTC"
                : "Partial · 1 of 4 reports · Codex Jan 12 report pending; saved report excluded",
            providers: providers,
            rows: base.rows
        )
    }

    @Test
    func standardReportsBothCoverTheCurrentUTCDay() throws {
        let today = SyntheticDashboard.snapshot.accountPeriods.today
        let openCode = try #require(today.providers.first { $0.id == "opencode-go" })
        let codex = try #require(today.providers.first { $0.id == "codex" })
        #expect(today.confirmedTokens == 1_000)
        #expect(today.reportsReceived == 2)
        #expect(openCode.updated.contains("Covered Jan 12 UTC"))
        #expect(codex.updated.contains("Covered Jan 12 UTC"))
        #expect(codex.updated.contains("Retrieved 10:29"))
        #expect(!today.status.localizedCaseInsensitiveContains("pending"))
    }

    @Test
    func staleCodexExcludesOnlyTheUnsupportedCurrentDay() throws {
        let snapshots = self.codexThroughYesterday
        let today = snapshots.today
        let codex = try #require(today.providers.first { $0.id == "codex" })
        let openCode = try #require(today.providers.first { $0.id == "opencode-go" })
        #expect(today.confirmedTokens == 600)
        #expect(today.isLowerBound)
        #expect(today.reportedRequests == 5)
        #expect(today.requestsArePartial)
        #expect(today.reportsReceived == 1)
        #expect(today.reportsEligible == 4)
        #expect(today.status.contains("1 of 4"))
        #expect(today.status.localizedCaseInsensitiveContains("pending"))
        #expect(today.status.contains("excluded"))
        #expect(codex.updated.contains("Covered through Jan 11 UTC"))
        #expect(codex.updated.contains("Retrieved 10:29"))
        #expect(codex.detail.contains("excluded"))
        #expect(openCode.updated.contains("Covered Jan 12 UTC"))
        #expect(today.providers.first { $0.id == "command-code" }?.kind == "Billing cycle")
        #expect(SyntheticDashboard.snapshot.periods.today.tokens == 240)
    }

    @Test
    func staleCodexRemainsIncludedInOverlappingPeriods() throws {
        let snapshots = self.codexThroughYesterday
        let expected: [(AccountPeriodUsage, Int)] = [
            (snapshots.sevenDays, 3_100),
            (snapshots.thirtyDays, 9_000),
            (snapshots.allTime, 14_000),
        ]
        for (usage, tokens) in expected {
            let codex = try #require(usage.providers.first { $0.id == "codex" })
            #expect(usage.confirmedTokens == tokens)
            #expect(usage.reportsReceived == 2)
            #expect(usage.reportsEligible == 4)
            #expect(usage.status.contains("2 of 4"))
            #expect(codex.detail.contains("Cached report included"))
            #expect(codex.updated.contains("Covered through Jan 11 UTC"))
            #expect(codex.updated.contains("Retrieved 10:29"))
            #expect(usage.providers.first { $0.id == "command-code" }?.kind == "Billing cycle")
        }
    }

    @Test
    func staleCodexTodayCardRendersPendingAndExclusion() {
        let snapshot = SyntheticDashboard.snapshot
        let frames = self.harness.frames(
            AccountStatisticsBody(
                usage: self.codexThroughYesterday.today,
                providers: snapshot.providers,
                quotaUpdated: snapshot.accountUpdated
            )
        )
        #expect(frames["account-report-opencode-go-summary"] != nil)
        #expect(frames["account-report-codex-summary"] != nil)
        #expect(frames["account-report-codex-detail"] != nil)
        #expect(frames["account-report-codex-updated"] != nil)
    }
}
