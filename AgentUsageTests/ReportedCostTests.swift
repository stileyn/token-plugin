import Testing

struct ReportedCostTests {
    private struct Expected {
        let period: UsagePeriod
        let cost: String
        let coverage: String
        let tokens: Int
        let requests: Int
    }

    @Test
    func selectedPeriodCostsCoverOnlyTheirReportedUTCRange() throws {
        let expected: [Expected] = [
            Expected(
                period: .today,
                cost: "Reported $0.12 · Selected UTC period",
                coverage: "Jan 12",
                tokens: 1_000,
                requests: 5
            ),
            Expected(
                period: .sevenDays,
                cost: "Reported $0.84 · Selected UTC period",
                coverage: "Jan 6 – Jan 12, 2026",
                tokens: 3_100,
                requests: 15
            ),
            Expected(
                period: .thirtyDays,
                cost: "Reported cost unavailable for selected UTC period",
                coverage: "Dec 14, 2025 – Jan 12, 2026",
                tokens: 9_000,
                requests: 42
            ),
            Expected(
                period: .allTime,
                cost: "Reported $4.20 · Selected UTC period",
                coverage: "Dec 1, 2025 – Jan 12, 2026",
                tokens: 14_000,
                requests: 68
            ),
        ]
        let billingCycle = SyntheticAccountStatistics.snapshots.today.providers.first { report in
            report.id == "command-code"
        }
        for item in expected {
            let usage = SyntheticAccountStatistics.snapshots.snapshot(for: item.period)
            let openCode = try #require(usage.providers.first { $0.id == "opencode-go" })
            #expect(openCode.detail == item.cost)
            #expect(openCode.updated == "Covered \(item.coverage) UTC · Retrieved 10:30")
            #expect(usage.confirmedTokens == item.tokens)
            #expect(usage.reportedRequests == item.requests)
            #expect(usage.providers.first { $0.id == "command-code" } == billingCycle)
        }
    }
    @Test
    func codexCoverageMatchesTheSelectedUTCRange() throws {
        let ranges: [(UsagePeriod, String)] = [
            (.today, "Jan 12"),
            (.sevenDays, "Jan 6 – Jan 12, 2026"),
            (.thirtyDays, "Dec 14, 2025 – Jan 12, 2026"),
            (.allTime, "Dec 1, 2025 – Jan 12, 2026"),
        ]
        let tokens: [UsagePeriod: Int] = [
            .today: 400, .sevenDays: 1_300, .thirtyDays: 3_800, .allTime: 6_000,
        ]
        for (period, range) in ranges {
            let usage = SyntheticAccountStatistics.snapshots.snapshot(for: period)
            let codex = try #require(usage.providers.first { $0.id == "codex" })
            let total = try #require(tokens[period])
            #expect(codex.updated == "Covered \(range) UTC · Retrieved 10:29")
            #expect(codex.summary == "\(total.formatted()) tokens")
            #expect(codex.detail == "Requests and models unavailable · Cached report included")
        }
    }
}
