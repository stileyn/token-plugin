import Testing

struct DashboardSnapshotTests {
    @Test
    func commandCodeGOATHasThreeOrderedWindows() throws {
        let provider = try #require(
            SyntheticDashboard.snapshot.providers.first { $0.name == "Command Code" })

        #expect(provider.plan == "GOAT")
        #expect(provider.windows.map(\.name) == ["Session (5h)", "Weekly", "Monthly"])
        #expect(provider.windows.map(\.usedPercent) == [20, 40, 25])
        #expect(
            provider.windows.allSatisfy { !$0.resetText.isEmpty && !$0.resetAccessibility.isEmpty })
    }

    @Test
    func periodChangesPreserveAccountProviders() {
        let snapshot = SyntheticDashboard.snapshot
        let expectedTokens: [UsagePeriod: Int] = [
            .today: 240,
            .sevenDays: 720,
            .thirtyDays: 980,
            .allTime: 1_200,
        ]
        let expectedRequests: [UsagePeriod: Int] = [
            .today: 3,
            .sevenDays: 7,
            .thirtyDays: 10,
            .allTime: 12,
        ]
        let expectedRanges: [UsagePeriod: String] = [
            .today: "Jan 12, 2026",
            .sevenDays: "Jan 6 – Jan 12, 2026",
            .thirtyDays: "Dec 14, 2025 – Jan 12, 2026",
            .allTime: "Dec 1, 2025 – Jan 12, 2026",
        ]
        var selection = DashboardSelection()

        for period in UsagePeriod.allCases {
            selection.select(period)
            let output = snapshot.periods.snapshot(for: period)
            #expect(selection.period == period)
            #expect(output.dateRange == expectedRanges[period])
            #expect(output.requests == expectedRequests[period])
            #expect(output.tokens == expectedTokens[period])
            #expect(output.rows.map(\.route) == ["Command Code via OpenCode", "Codex"])
        }

        selection.select(.today)
        let today = snapshot.periods.snapshot(for: selection.period)
        #expect(selection.period == .today)
        #expect(today.tokens == 240)
        #expect(today.requests == 3)
    }

    @Test
    func rangesAndRowSumsReconcile() {
        let snapshot = SyntheticDashboard.snapshot

        #expect(snapshot.periods.allTime.dateRange == "Dec 1, 2025 – Jan 12, 2026")
        for period in UsagePeriod.allCases {
            let output = snapshot.periods.snapshot(for: period)
            #expect(output.rows.reduce(0) { $0 + $1.requests } == output.requests)
            #expect(output.rows.reduce(0) { $0 + $1.tokens } == output.tokens)
        }
    }

    @Test
    func openCodePlanAppearsOnce() throws {
        let provider = try #require(
            SyntheticDashboard.snapshot.providers.first { $0.id == "opencode-go" })

        #expect(provider.name == "OpenCode")
        #expect(provider.plan == "Go")
    }

    @Test
    func resetFixturesKeepZeroDistinctFromUnavailable() throws {
        let monthly = SyntheticDashboard.monthlyOnly.providers.first { $0.id == "command-code" }
        let firstUse = SyntheticDashboard.firstUse.providers.first { $0.id == "command-code" }
        let unavailable = try #require(
            SyntheticDashboard.unavailable.providers.first { $0.id == "opencode-go" })

        #expect(monthly?.windows.map(\.resetText).allSatisfy { !$0.isEmpty } == true)
        #expect(
            firstUse?.windows.map(\.resetText) == [
                "5h from first request",
                "7d from first request",
                "12d 8h",
            ])
        #expect(unavailable.windows.first?.usedPercent == nil)
        #expect(unavailable.windows.first?.usedRatio == nil)
    }

    @Test
    func sevenDayAndTodayExamplesReconcile() {
        let snapshot = SyntheticDashboard.snapshot

        #expect(snapshot.periods.sevenDays.requests == 7)
        #expect(snapshot.periods.sevenDays.tokens == 720)
        #expect(snapshot.periods.sevenDays.rows.first?.requests == 6)
        #expect(snapshot.periods.sevenDays.rows.first?.tokens == 630)
        #expect(snapshot.periods.today.requests == 3)
        #expect(snapshot.periods.today.tokens == 240)
    }

    @Test
    func zeroUsageHasAnEmptyMeter() throws {
        let provider = try #require(
            SyntheticDashboard.snapshot.providers.first { $0.name == "Kimi Code" })
        let window = try #require(provider.windows.first)

        #expect(window.usedPercent == 0)
        #expect(window.usedRatio == 0)
        #expect(window.usedText == "0%")
    }

    @Test
    func emptySnapshotHasNoFabricatedActivity() {
        let snapshot = DashboardSnapshot.empty

        #expect(snapshot.providers.isEmpty)
        #expect(snapshot.periods.today.rows.isEmpty)
        #expect(snapshot.periods.today.requests == 0)
        #expect(snapshot.periods.today.tokens == 0)
        #expect(snapshot.headerPhrases.map(\.text) == ["Local history unavailable"])
    }

    @Test
    func headerContainsAllSixPhrasesInOrder() {
        #expect(
            SyntheticDashboard.snapshot.headerPhrases.map(\.text) == [
                "720 tokens in 7 days",
                "240 tokens today",
                "Mostly Model A",
                "Busiest on Sunday",
                "2 prompts today",
                "3 sessions today",
            ])
    }
}
