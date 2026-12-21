import Foundation

struct LocalSourceSummary: Sendable {
    let lastSuccessfulAt: Date
    let tokens: Int64
    let isLowerBound: Bool
    var isStale: Bool
}

struct LocalHistoryPeriods: Sendable {
    let today: LocalPeriodSummary
    let sevenDays: LocalPeriodSummary
    let thirtyDays: LocalPeriodSummary
    let allTime: LocalPeriodSummary
    let sourceSummaries: [LocalHistoryStoreKey: LocalSourceSummary]

    var presentation: PeriodSnapshots {
        PeriodSnapshots(
            today: self.today.presentation(calendar: self.calendar),
            sevenDays: self.sevenDays.presentation(calendar: self.calendar),
            thirtyDays: self.thirtyDays.presentation(calendar: self.calendar),
            allTime: self.allTime.presentation(calendar: self.calendar)
        )
    }

    let calendar: Calendar

    @MainActor
    static func project(
        _ history: LocalHistorySnapshot,
        sources: [LocalHistoryStoreKey: LocalHistorySnapshot],
        reader: LocalHistoryReader,
        mapping: LocalProviderMapping,
        current: @MainActor () -> (calendar: Calendar, now: Date)
    ) async throws -> Self {
        while !Task.isCancelled {
            let context = current()
            let result = try await reader.periods(
                from: history,
                sources: sources,
                calendar: context.calendar,
                now: context.now,
                mapping: mapping
            )
            try Task.checkCancellation()
            let latest = current()
            let sameDay = context.calendar.isDate(context.now, inSameDayAs: latest.now)
            if context.calendar == latest.calendar, sameDay {
                return result
            }
        }
        throw CancellationError()
    }

    static func compute(
        from history: LocalHistorySnapshot,
        sources: [LocalHistoryStoreKey: LocalHistorySnapshot],
        calendar: Calendar,
        now: Date,
        mapping: LocalProviderMapping
    ) throws -> Self {
        try Task.checkCancellation()
        let aggregation = LocalHistoryAggregation(
            calendar: calendar,
            now: now,
            mapping: mapping
        )
        let gaps = history.issues.sorted()
        let thirtyDaySummary = try aggregation.summarize(
            history.records,
            period: .thirtyDays,
            sourceGaps: gaps
        )
        let allTimeSummary = try aggregation.summarize(
            history.records,
            period: .allTime,
            sourceGaps: gaps
        )
        let summaries = try self.sourceSummaries(
            from: sources,
            allTime: allTimeSummary,
            mergedIssues: history.issues
        )
        return try Self(
            today: aggregation.summarize(history.records, period: .today, sourceGaps: gaps),
            sevenDays: aggregation.summarize(history.records, period: .sevenDays, sourceGaps: gaps),
            thirtyDays: thirtyDaySummary,
            allTime: allTimeSummary,
            sourceSummaries: summaries,
            calendar: calendar
        )
    }

    private static func sourceSummaries(
        from sources: [LocalHistoryStoreKey: LocalHistorySnapshot],
        allTime: LocalPeriodSummary,
        mergedIssues: Set<String>
    ) throws -> [LocalHistoryStoreKey: LocalSourceSummary] {
        try Task.checkCancellation()
        guard !sources.isEmpty else {
            return [:]
        }
        let dataGaps = Set(allTime.gaps).subtracting(mergedIssues)
        var summaries: [LocalHistoryStoreKey: LocalSourceSummary] = [:]
        for (kind, source) in sources {
            let records = source.records.filter { record in
                guard let date = record.timestamp else {
                    return false
                }
                return date <= allTime.rangeEnd && record.kind.isModelResponse
                    && record.tokens.total > 0
            }
            let tokens = try LocalTokenUsage.checkedSum(records.map(\.tokens.total))
            let incomplete = !source.issues.isEmpty || !dataGaps.isEmpty
            if tokens > 0 || !incomplete {
                summaries[kind] = LocalSourceSummary(
                    lastSuccessfulAt: allTime.rangeEnd,
                    tokens: tokens,
                    isLowerBound: incomplete && tokens > 0,
                    isStale: false
                )
            }
        }
        return summaries
    }
}
