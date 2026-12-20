import Foundation
import Testing

struct LocalHeaderCalendarTests {
    @Test
    func earliestTiedDateWinsAndWeekdayUsesTheSuppliedLocale() throws {
        let records = try [
            LocalRecordFixture(
                id: "outside",
                date: LocalUsageFixtures.date("2026-12-07T12:00:00Z"),
                tokens: 900
            ).record(),
            LocalRecordFixture(id: "first", date: LocalUsageFixtures.date("2026-12-14T12:00:00Z"))
                .record(),
            LocalRecordFixture(id: "second", date: LocalUsageFixtures.date("2026-12-15T12:00:00Z"))
                .record(),
        ]
        let periods = try self.periods(records, now: "2026-12-16T12:00:00Z", zone: "UTC")
        #expect(try periods.sevenDays.busiestDay == LocalUsageFixtures.date("2026-12-14T00:00:00Z"))
        let english = LocalDashboardPresentation.snapshot(
            periods,
            locale: Locale(identifier: "en_US")
        )
        let french = LocalDashboardPresentation.snapshot(
            periods,
            locale: Locale(identifier: "fr_FR")
        )
        #expect(
            english.headerPhrases.first { $0.id == "busiest-weekday" }?.text == "Busiest on Monday"
        )
        #expect(
            french.headerPhrases.first { $0.id == "busiest-weekday" }?.text == "Busiest on lundi"
        )
    }

    @Test
    func localDateGroupingAcrossDSTAndMidnightKeepsOneResponseSet() throws {
        let records = try [
            LocalRecordFixture(
                id: "before-window",
                date: LocalUsageFixtures.date("2026-03-02T07:59:59Z"),
                tokens: 900
            ).record(),
            LocalRecordFixture(
                id: "last-night",
                date: LocalUsageFixtures.date("2026-03-08T07:30:00Z"),
                tokens: 200
            ).record(),
            LocalRecordFixture(
                id: "after-jump",
                date: LocalUsageFixtures.date("2026-03-08T10:00:00Z"),
                tokens: 100
            ).record(),
        ]
        let periods = try self.periods(
            records,
            now: "2026-03-09T06:59:59Z",
            zone: "America/Los_Angeles"
        )
        #expect(periods.today.tokens == 100)
        #expect(periods.sevenDays.tokens == 300)
        #expect(try periods.sevenDays.busiestDay == LocalUsageFixtures.date("2026-03-07T08:00:00Z"))
        let next = try self.periods(
            records,
            now: "2026-03-09T07:00:00Z",
            zone: "America/Los_Angeles"
        )
        let snapshot = LocalDashboardPresentation.snapshot(
            next,
            locale: Locale(identifier: "en_US")
        )
        #expect(
            !snapshot.headerPhrases.contains { phrase in
                phrase.id == "today-tokens" || phrase.id == "today-sessions"
            }
        )
        #expect(next.sevenDays.tokens == 300)
    }

    @Test
    func replayConflictsAndAutomaticRecordsUseExistingEligibility() throws {
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let original = try LocalRecordFixture(id: "a", date: date).record()
        let independent = try LocalRecordFixture(id: "b", date: date).record()
        let compaction = try LocalRecordFixture(id: "compact", date: date, kind: .compaction)
            .record()
        let tool = try LocalRecordFixture(id: "tool", date: date, kind: .toolResult).record()
        let other = try LocalRecordFixture(id: "other", date: date, kind: .other).record()
        let records = [original, original, independent, compaction, tool, other]
        let periods = try self.periods(records, now: "2026-12-16T12:00:00Z", zone: "UTC")
        let snapshot = LocalDashboardPresentation.snapshot(
            periods,
            locale: Locale(identifier: "en_US")
        )
        #expect(periods.today.tokens == 360)
        #expect(periods.today.requests == 3)
        #expect(snapshot.headerPhrases.last?.text == "1 session today")
        #expect(!snapshot.headerPhrases.contains { $0.id == "today-prompts" })
        let conflict = try LocalRecordFixture(id: "a", date: date, tokens: 1).record()
        let disputed = try self.periods(
            records + [conflict],
            now: "2026-12-16T12:00:00Z",
            zone: "UTC"
        )
        #expect(disputed.sevenDays.busiestDay == nil)
        #expect(
            LocalDashboardPresentation.snapshot(disputed, locale: Locale(identifier: "en_US"))
                .headerPhrases.isEmpty
        )
    }

    @Test
    func repeatedPromptTextAndPopulatedCallerMetadataDoNotProveHumanCoverage() async throws {
        let fixture = try CodexHistoryFixture()
        let prompt = """
            {"type":"event_msg","payload":{"type":"user_message",
            "message":"Repeated synthetic input","client_id":"synthetic-caller"}}
            """.replacingOccurrences(of: "\n", with: "")
        let turn = """
            {"type":"event_msg","payload":{"type":"task_started","turn_id":"turn","client_turn_id":"synthetic-turn"}}
            """
        var data = CodexHistoryFixture.responses("root", replies: ["a", "b"], input: 100)
        data.append(Data((prompt + "\n" + turn + "\n" + prompt + "\n").utf8))
        _ = try fixture.write(data, path: "sessions/a.jsonl")
        _ = try fixture.write(data, path: "archived_sessions/a.jsonl.zst", compressed: true)
        let result = try await CodexUsageReader().read(from: [fixture.root], limits: .standard)
        #expect(result.history.issues.isEmpty)
        let periods = try self.periods(
            result.history.records,
            now: "2026-12-19T12:00:00Z",
            zone: "UTC"
        )
        let snapshot = LocalDashboardPresentation.snapshot(
            periods,
            locale: Locale(identifier: "en_US")
        )
        #expect(periods.today.requests == 2)
        #expect(periods.today.tokens == 240)
        #expect(snapshot.headerPhrases.last?.text == "1 session today")
        #expect(!snapshot.headerPhrases.contains { $0.id == "today-prompts" })
    }

    private func periods(
        _ records: [LocalUsageRecord],
        now: String,
        zone: String
    ) throws -> LocalHistoryPeriods {
        try LocalHistoryPeriods.compute(
            from: LocalHistorySnapshot(records: records, issues: []),
            sources: [:],
            calendar: LocalUsageFixtures.calendar(timeZone: zone),
            now: LocalUsageFixtures.date(now),
            mapping: LocalProviderMapping(customAliases: [:])
        )
    }
}
