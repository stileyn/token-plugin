import Testing

struct StatisticsContentTests {
    @Test
    func localProviderAndModelProjectionsReconcile() {
        for period in UsagePeriod.allCases {
            let usage = SyntheticDashboard.snapshot.periods.snapshot(for: period)
            #expect(usage.providers.reduce(0) { $0 + $1.tokens } == usage.tokens)
            #expect(usage.providers.reduce(0) { $0 + ($1.requests ?? 0) } == usage.requests)
            #expect(usage.rows.reduce(0) { $0 + $1.tokens } == usage.tokens)
            #expect(usage.rows.reduce(0) { $0 + $1.requests } == usage.requests)
        }
        #expect(SyntheticDashboard.snapshot.periods.today.tokens == 240)
        #expect(SyntheticDashboard.snapshot.periods.sevenDays.tokens == 720)
    }

    @Test
    func accountCoverageExcludesLocalUsageAndBillingCycles() {
        let account = SyntheticDashboard.snapshot.accountPeriods.today
        #expect(account.confirmedTokens == 1_000)
        #expect(account.isLowerBound)
        #expect(account.reportedRequests == 5)
        #expect(account.requestsArePartial)
        #expect(account.reportsReceived == 2)
        #expect(account.reportsEligible == 4)
        #expect(SyntheticDashboard.snapshot.periods.today.tokens == 240)
        #expect(account.providers.first { $0.id == "command-code" }?.kind == "Billing cycle")
        #expect(account.providers.first { $0.id == "kimi" }?.kind == "Limits only")
    }

    @Test
    func accountPeriodsRemainIndependentFromLocalPeriods() {
        let accounts = SyntheticDashboard.snapshot.accountPeriods
        #expect(accounts.today.confirmedTokens == 1_000)
        #expect(accounts.sevenDays.confirmedTokens == 3_100)
        #expect(accounts.thirtyDays.confirmedTokens == 9_000)
        #expect(accounts.allTime.confirmedTokens == 14_000)
        #expect(SyntheticDashboard.snapshot.periods.allTime.tokens == 1_200)
    }

    @Test
    func limitsKeepTheirIdentityAcrossScopesAndPeriods() {
        let providers = SyntheticDashboard.snapshot.providers
        let command = providers.first { $0.id == "command-code" }
        #expect(
            command?.windows.map(\.id) == ["command-session", "command-weekly", "command-monthly"])
        #expect(
            command?.windows.map(\.resetAccessibility) == [
                "January 12, 2026 at 13:00",
                "January 15, 2026 at 16:30",
                "January 24, 2026 at 18:30",
            ])
        #expect(
            command?.windows.map(\.accessibilityDescription) == [
                "Session (5h), 20% used, reset 2h 30m, exact reset January 12, 2026 at 13:00",
                "Weekly, 40% used, reset 3d 6h, exact reset January 15, 2026 at 16:30",
                "Monthly, 25% used, reset 12d 8h, exact reset January 24, 2026 at 18:30",
            ])
        for period in UsagePeriod.allCases {
            let account = SyntheticDashboard.snapshot.accountPeriods.snapshot(for: period)
            #expect(
                account.providers.first { $0.id == "command-code" }?.summary
                    == "2,400 tokens · 18 requests")
        }
    }
}
