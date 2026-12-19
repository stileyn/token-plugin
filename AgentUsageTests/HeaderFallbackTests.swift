import Testing

struct HeaderFallbackTests {
    @Test
    func emptyMetricsRespectHistoryStatus() {
        let cases: [(PeriodDataStatus, String)] = [
            (.loading, "Loading local history…"),
            (.unavailable, "Local history unavailable"),
            (.partial, "Incomplete local history"),
            (.empty, "No local activity"),
            (.complete, "Local history"),
        ]
        for (status, expected) in cases {
            let usage = PeriodUsage(
                requests: 0,
                tokens: 0,
                dateRange: "",
                rows: [],
                providers: [],
                requestsAvailable: status == .empty || status == .complete,
                tokensAvailable: status == .empty || status == .complete,
                isLowerBound: status == .partial,
                status: status,
                unavailableSources: []
            )
            let periods = PeriodSnapshots(
                today: usage,
                sevenDays: usage,
                thirtyDays: usage,
                allTime: usage
            )
            let snapshot = DashboardSnapshot(
                providers: [],
                periods: periods,
                headerPhrases: [],
                accountUpdated: nil
            )
            #expect(snapshot.presentationHeaderPhrases.map(\.text) == [expected])
            #expect(usage.presentedDateRange == expected)
            var rotation = HeaderRotation()
            rotation.updatePhrases(snapshot.presentationHeaderPhrases)
            #expect(rotation.currentPhrase == expected)
            #expect(!rotation.canRotate)
        }
    }

    @Test
    func releaseEquivalentNeverClaimsEmptyHistory() {
        let snapshot = DashboardSnapshot.empty
        #expect(snapshot.presentationHeaderPhrases.map(\.text) == ["Local history unavailable"])
        #expect(snapshot.periods.all.allSatisfy { $0.dateRange == "Local history unavailable" })
    }
    @Test
    func mixedKnownAndUnreadablePeriodsRemainIncomplete() {
        let known = PeriodUsage(requests: 0, tokens: 0, dateRange: "Jan 12, 2026", rows: [])
        let mixed = PeriodSnapshots(
            today: known, sevenDays: .empty, thirtyDays: known, allTime: known
        )
        #expect(mixed.headerFallback == "Incomplete local history")
        #expect(known.presentedDateRange == "Jan 12, 2026")
    }
}
