import Foundation
import Testing

struct LocalHistoryAggregationTests {
    private func aggregator() throws -> LocalHistoryAggregation {
        try LocalHistoryAggregation(
            calendar: LocalUsageFixtures.calendar(),
            now: LocalUsageFixtures.date("2026-12-16T12:00:00Z"),
            mapping: LocalProviderMapping(customAliases: [:])
        )
    }

    @Test
    func repliesReplaysToolStepsCompactionAndSubagentsStayDistinct() throws {
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let first = try LocalRecordFixture(id: "reply-a", date: date).record()
        let records = try [
            first, first,
            LocalRecordFixture(id: "reply-b", date: date).record(),
            LocalRecordFixture(id: "compaction", date: date, kind: .compaction).record(),
            LocalRecordFixture(id: "tool", date: date, kind: .toolResult).record(),
            LocalRecordFixture(id: "failure", date: date, tokens: 0).record(),
            LocalRecordFixture(id: "reply-a", date: date, session: "child").record(),
        ]
        let output = try self.aggregator().summarize(records, period: .today, sourceGaps: [])
        #expect(output.requests == 4)
        #expect(output.tokens == 480)
        #expect(output.sessions == 2)
        #expect(output.status == .complete)
    }

    @Test
    func commandAliasesAndSameModelOnAnotherRouteReconcileOnce() throws {
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let records = try [
            LocalRecordFixture(id: "a", date: date, provider: "commandcode").record(),
            LocalRecordFixture(id: "b", date: date, provider: "commandcode-plan").record(),
            LocalRecordFixture(id: "c", date: date, provider: "command-code").record(),
        ]
        let aggregator = try self.aggregator()
        let first = try aggregator.summarize(records + [records[0]], period: .today, sourceGaps: [])
        #expect(first.requests == 3)
        #expect(first.tokens == 360)
        #expect(first.sessions == 1)
        let additional = try LocalRecordFixture(id: "d", date: date, provider: "opencode-go")
            .record()
        let combined = try aggregator.summarize(
            records + [additional], period: .today, sourceGaps: []
        )
        #expect(combined.tokens == 480)
        #expect(combined.requests == 4)
        #expect(combined.sessions == 1)
        #expect(combined.models.count == 2)
        #expect(combined.providers.map(\.tokens) == [360, 120])
        let view = combined.presentation(calendar: aggregator.calendar)
        #expect(view.tokens == 480)
        #expect(view.requests == 4)
        #expect(view.rows.reduce(0) { $0 + $1.tokens } == 480)
        #expect(view.providers.reduce(0) { $0 + $1.tokens } == 480)
        #expect(
            view.rows.map(\.route) == ["Command Code via OpenCode", "OpenCode Go via OpenCode"])
    }

    @Test
    func largeRequestAndTokenTotalsRemainExact() throws {
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let counts = [(4_000, Int64(1_125_000)), (120, Int64(508_333)), (5, Int64(46_913))]
        var records: [LocalUsageRecord] = []
        for (group, item) in counts.enumerated() {
            for index in 0..<item.0 {
                let adjustment: Int64 =
                    group == 1 && index == 0 ? 40 : group == 2 && index == 0 ? 2 : 0
                records.append(
                    try LocalRecordFixture(
                        id: "\(group)-\(index)",
                        date: date,
                        tokens: item.1 + adjustment,
                        model: "model-\(group)"
                    ).record()
                )
            }
        }
        let result = try self.aggregator().summarize(records, period: .allTime, sourceGaps: [])
        #expect(result.requests == 4_125)
        #expect(result.tokens == 4_561_234_567)
        #expect(result.models.map(\.tokens) == [4_500_000_000, 61_000_000, 234_567])
    }

    @Test
    func missingDatesConflictsAndNamedGapsCannotBecomeZero() throws {
        let aggregator = try self.aggregator()
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let good = try LocalRecordFixture(id: "good", date: date, tokens: 90).record()
        let missing = try LocalRecordFixture(id: "undated", date: nil).record()
        let conflict = try LocalRecordFixture(id: "good", date: date, tokens: 91).record()
        let partial = try aggregator.summarize(
            [good, missing], period: .today, sourceGaps: ["OpenCode"]
        )
        let view = partial.presentation(calendar: aggregator.calendar)
        #expect(partial.tokens == 90)
        #expect(partial.sessions == nil)
        #expect(view.isLowerBound)
        #expect(view.tokensAvailable)
        #expect(!view.requestsAvailable)
        let disputed = try aggregator.summarize([good, conflict], period: .today, sourceGaps: [])
        #expect(disputed.requests == 0)
        #expect(!disputed.presentation(calendar: aggregator.calendar).tokensAvailable)
        let empty = try aggregator.summarize([], period: .today, sourceGaps: [])
        #expect(empty.status == .empty)
        #expect(empty.presentation(calendar: aggregator.calendar).tokensAvailable)
        #expect(empty.sessions == 0)
    }
}
