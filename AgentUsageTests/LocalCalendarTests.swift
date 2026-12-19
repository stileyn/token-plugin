import Foundation
import Testing

struct LocalCalendarTests {
    private func aggregator(
        timeZone: String = "UTC", now: String = "2026-12-16T12:00:00Z"
    ) throws -> LocalHistoryAggregation {
        try LocalHistoryAggregation(
            calendar: LocalUsageFixtures.calendar(timeZone: timeZone),
            now: LocalUsageFixtures.date(now),
            mapping: LocalProviderMapping(customAliases: [:])
        )
    }

    @Test
    func fixedWindowsShowCalendarBoundsEvenWhenEmpty() throws {
        let aggregator = try self.aggregator()
        let record = try LocalRecordFixture(
            id: "one", date: LocalUsageFixtures.date("2026-12-13T10:00:00Z")
        ).record()
        for records in [[record], []] {
            let result = try aggregator.summarize(records, period: .sevenDays, sourceGaps: [])
            let expectedStart = try LocalUsageFixtures.date("2026-12-10T00:00:00Z")
            #expect(result.rangeStart == expectedStart)
            #expect(result.rangeEnd == aggregator.now)
            let range = result.presentation(
                calendar: aggregator.calendar, locale: Locale(identifier: "en_US")
            ).dateRange
            #expect(range.contains("10"))
            #expect(range.contains("16"))
        }
    }

    @Test
    func missingProviderAndLiteralUnknownHaveDistinctProjectionIdentities() throws {
        let aggregator = try self.aggregator()
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let records = try [
            LocalRecordFixture(id: "missing", date: date, provider: nil).record(),
            LocalRecordFixture(id: "literal", date: date, provider: "unknown").record(),
        ]
        let result = try aggregator.summarize(records, period: .today, sourceGaps: [])
        let presentation = result.presentation(calendar: aggregator.calendar)
        #expect(presentation.providers.count == 2)
        #expect(Set(presentation.providers.map(\.id)).count == 2)
        #expect(Set(presentation.rows.map(\.id)).count == 2)
        let expected = ["known:unknown", "missing"]
        #expect(result.models.map(\.key.provider.stableID) == expected)
        let reversed = try aggregator.summarize(records.reversed(), period: .today, sourceGaps: [])
        #expect(reversed.models.map(\.key.provider.stableID) == expected)
    }

    @Test
    func midnightFutureAndSessionMembershipUseTheProvidedCalendar() throws {
        let aggregator = try self.aggregator()
        let records = try [
            LocalRecordFixture(
                id: "before", date: LocalUsageFixtures.date("2026-12-15T23:59:59Z")
            ).record(),
            LocalRecordFixture(
                id: "boundary", date: LocalUsageFixtures.date("2026-12-16T00:00:00Z")
            ).record(),
            LocalRecordFixture(
                id: "future", date: LocalUsageFixtures.date("2026-12-17T00:00:00Z")
            ).record(),
        ]
        let today = try aggregator.summarize(records, period: .today, sourceGaps: [])
        #expect(today.requests == 1)
        #expect(today.sessions == 1)
        let week = try aggregator.summarize(records, period: .sevenDays, sourceGaps: [])
        #expect(week.requests == 2)
        #expect(week.sessions == 1)
        let changed = try self.aggregator(timeZone: "America/Los_Angeles")
        #expect(try changed.summarize(records, period: .today, sourceGaps: []).requests == 0)
    }

    @Test
    func sevenAndThirtyDaysIncludeTheirStartAndExcludeOneInstantEarlier() throws {
        let aggregator = try self.aggregator()
        for (period, start) in [
            (UsagePeriod.sevenDays, "2026-12-10T00:00:00Z"), (.thirtyDays, "2026-11-17T00:00:00Z"),
        ] {
            let boundary = try LocalUsageFixtures.date(start)
            #expect(aggregator.start(of: period) == boundary)
            let records = try [
                LocalRecordFixture(id: "exact", date: boundary).record(),
                LocalRecordFixture(id: "before", date: boundary.addingTimeInterval(-0.001))
                    .record(),
            ]
            #expect(try aggregator.summarize(records, period: period, sourceGaps: []).requests == 1)
        }
    }

    @Test
    func calendarDaysHandleDaylightSavingTransitions() throws {
        let spring = try self.aggregator(timeZone: "America/New_York", now: "2026-03-10T12:00:00Z")
        let springStart = try LocalUsageFixtures.date("2026-03-04T05:00:00Z")
        #expect(spring.start(of: .sevenDays) == springStart)
        let autumn = try self.aggregator(timeZone: "America/New_York", now: "2026-11-03T12:00:00Z")
        let autumnStart = try LocalUsageFixtures.date("2026-10-28T04:00:00Z")
        #expect(autumn.start(of: .sevenDays) == autumnStart)
    }

    @Test
    func tiedRowsSortByStableProviderModelAndRoute() throws {
        let aggregator = try self.aggregator()
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let records = try [
            LocalRecordFixture(id: "b", date: date, provider: "b", model: "model-z").record(),
            LocalRecordFixture(id: "a", date: date, provider: "aaa", model: "model-b").record(),
            LocalRecordFixture(id: "c", date: date, provider: "aaa", model: "model-a").record(),
            LocalRecordFixture(id: "unknown", date: date, provider: "z", model: nil).record(),
        ]
        let result = try aggregator.summarize(records.reversed(), period: .allTime, sourceGaps: [])
        #expect(result.models.map(\.key.provider.id) == ["aaa", "aaa", "b", "z"])
        #expect(result.models.map(\.key.modelID) == ["model-a", "model-b", "model-z", nil])
        #expect(
            result.presentation(calendar: aggregator.calendar).rows.last?.name == "Unknown model")
    }
}
