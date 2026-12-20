import Foundation
import Testing

struct LocalHeaderSummaryTests {
    @Test
    func weekAndTodayUseTheirOwnWindowsAndSkipZero() throws {
        let records = try [
            LocalRecordFixture(
                id: "old",
                date: LocalUsageFixtures.date("2026-12-08T12:00:00Z"),
                tokens: 900,
                model: "Model A"
            ).record(),
            LocalRecordFixture(
                id: "yesterday",
                date: LocalUsageFixtures.date("2026-12-15T12:00:00Z"),
                tokens: 300,
                model: "Model B"
            ).record(),
            LocalRecordFixture(
                id: "today",
                date: LocalUsageFixtures.date("2026-12-16T10:00:00Z"),
                tokens: 100,
                model: "Model C"
            ).record(),
        ]
        let snapshot = try self.snapshot(records)
        #expect(snapshot.headerPhrases.prefix(2).map(\.id) == ["seven-day-tokens", "today-tokens"])
        #expect(snapshot.headerPhrases.first?.text == "400 tokens in 7 days")
        #expect(
            snapshot.headerPhrases.map(\.id) == [
                "seven-day-tokens", "today-tokens", "top-model", "busiest-weekday",
                "today-sessions",
            ]
        )
        #expect(snapshot.headerPhrases.first { $0.id == "top-model" }?.text == "Mostly Model A")
        #expect(snapshot.headerPhrases.last?.text == "1 session today")
        #expect(!snapshot.headerPhrases.contains { $0.id == "today-prompts" })
        let sparse = try self.snapshot([records[1]])
        #expect(
            !sparse.headerPhrases.contains { $0.id == "today-tokens" || $0.id == "today-sessions" }
        )
    }

    @Test
    func emptyAndPartialKeepStaticFallbacks() throws {
        let empty = try self.snapshot([])
        #expect(empty.headerPhrases.isEmpty)
        #expect(empty.presentationHeaderPhrases.map(\.text) == ["No local activity"])
        let record = try LocalRecordFixture(
            id: "valid",
            date: LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        ).record()
        let partial = try self.snapshot([record], issues: ["Synthetic gap"])
        #expect(partial.headerPhrases.isEmpty)
        #expect(partial.presentationHeaderPhrases.map(\.text) == ["Incomplete local history"])
        #expect(partial.periods.today.tokens == 120)
        #expect(partial.periods.today.isLowerBound)
    }

    @Test
    func modelTiesUseActualIDAndAliasesKeepOneRoute() throws {
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let records = try [
            LocalRecordFixture(id: "a", date: date, model: "aa").record(),
            LocalRecordFixture(id: "b", date: date, model: "b").record(),
        ]
        #expect(
            try self.snapshot(records).headerPhrases.first { $0.id == "top-model" }?.text
                == "Mostly aa"
        )
        let aliases = try [
            LocalRecordFixture(id: "a", date: date, provider: "commandcode", model: "Shared")
                .record(),
            LocalRecordFixture(id: "b", date: date, provider: "commandcode-plan", model: "Shared")
                .record(),
        ]
        let snapshot = try self.snapshot(aliases)
        #expect(snapshot.headerPhrases.first { $0.id == "top-model" }?.text == "Mostly Shared")
        #expect(snapshot.periods.allTime.rows.count == 1)
    }

    @Test
    func uncertainModelOnlySuppressesRanking() throws {
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let known = try LocalRecordFixture(id: "known", date: date, model: "Shared").record()
        let variants = try [
            LocalRecordFixture(id: "unknown", date: date, model: nil).record(),
            LocalRecordFixture(id: "route", date: date, provider: "opencode-go", model: "Shared")
                .record(),
            LocalRecordFixture(id: "client", date: date, model: "Shared", client: .kimiCode)
                .record(),
        ]
        for variant in variants {
            let snapshot = try self.snapshot([known, variant])
            #expect(!snapshot.headerPhrases.contains { $0.id == "top-model" })
            #expect(snapshot.headerPhrases.first?.text == "240 tokens in 7 days")
            let sessions = variant.identity.client == .openCode ? "1 session" : "2 sessions"
            #expect(snapshot.headerPhrases.last?.text == "\(sessions) today")
            #expect(snapshot.periods.allTime.rows.count == 2)
        }
    }

    @Test
    func singularTokenUsesNativeNumberFormatting() throws {
        let record = try LocalRecordFixture(
            id: "one",
            date: LocalUsageFixtures.date("2026-12-16T10:00:00Z"),
            tokens: 1
        ).record()
        let phrases = try self.snapshot([record]).headerPhrases.map(\.text)
        #expect(phrases.prefix(2) == ["1 token in 7 days", "1 token today"])
    }

    private func snapshot(
        _ records: [LocalUsageRecord],
        issues: Set<String> = []
    ) throws -> DashboardSnapshot {
        let periods = try LocalHistoryPeriods.compute(
            from: LocalHistorySnapshot(records: records, issues: issues),
            sources: [:],
            calendar: LocalUsageFixtures.calendar(),
            now: LocalUsageFixtures.date("2026-12-16T12:00:00Z"),
            mapping: LocalProviderMapping(customAliases: [:])
        )
        return LocalDashboardPresentation.snapshot(periods, locale: Locale(identifier: "en_US"))
    }
}
