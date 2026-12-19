import Foundation
import Testing

struct LocalHeaderSummaryTests {
    @Test
    func weekAndTodayUseTheirOwnWindowsAndSkipZero() throws {
        let records = try [
            LocalRecordFixture(
                id: "old", date: LocalUsageFixtures.date("2026-12-08T12:00:00Z"), tokens: 900
            ).record(),
            LocalRecordFixture(
                id: "yesterday", date: LocalUsageFixtures.date("2026-12-15T12:00:00Z"), tokens: 300
            ).record(),
            LocalRecordFixture(
                id: "today", date: LocalUsageFixtures.date("2026-12-16T10:00:00Z"), tokens: 100
            ).record(),
        ]
        let snapshot = try self.snapshot(records)
        #expect(snapshot.headerPhrases.prefix(2).map(\.id) == ["seven-day-tokens", "today-tokens"])
        #expect(snapshot.headerPhrases.first?.text == "400 tokens in 7 days")
        #expect(snapshot.headerPhrases.last?.text == "1 session today")
        #expect(!snapshot.headerPhrases.contains { $0.id == "today-prompts" })
        let sparse = try self.snapshot([records[1]])
        #expect(
            !sparse.headerPhrases.contains { $0.id == "today-tokens" || $0.id == "today-sessions" })
    }

    @Test
    func emptyAndPartialKeepStaticFallbacks() throws {
        let empty = try self.snapshot([])
        #expect(empty.headerPhrases.isEmpty)
        #expect(empty.presentationHeaderPhrases.map(\.text) == ["No local activity"])
        let record = try LocalRecordFixture(
            id: "valid", date: LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        ).record()
        let partial = try self.snapshot([record], issues: ["Synthetic gap"])
        #expect(partial.headerPhrases.isEmpty)
        #expect(partial.presentationHeaderPhrases.map(\.text) == ["Incomplete local history"])
        #expect(partial.periods.today.tokens == 120)
        #expect(partial.periods.today.isLowerBound)
    }

    private func snapshot(
        _ records: [LocalUsageRecord], issues: Set<String> = []
    ) throws -> DashboardSnapshot {
        let periods = try LocalHistoryPeriods.compute(
            from: LocalHistorySnapshot(records: records, issues: issues),
            sources: [:],
            calendar: LocalUsageFixtures.calendar(),
            now: LocalUsageFixtures.date("2026-12-16T12:00:00Z")
        )
        return LocalDashboardPresentation.snapshot(periods)
    }
}
