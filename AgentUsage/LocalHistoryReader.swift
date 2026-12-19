import Foundation

struct LocalHistoryReadResult: Sendable {
    let source: LocalSourceSelection
    let history: OpenCodeReadSnapshot
}

struct LocalHistoryPeriods: Sendable {
    let today: LocalPeriodSummary
    let sevenDays: LocalPeriodSummary
    let thirtyDays: LocalPeriodSummary
    let allTime: LocalPeriodSummary

    var presentation: PeriodSnapshots {
        PeriodSnapshots(
            today: self.today.presentation(calendar: self.calendar),
            sevenDays: self.sevenDays.presentation(calendar: self.calendar),
            thirtyDays: self.thirtyDays.presentation(calendar: self.calendar),
            allTime: self.allTime.presentation(calendar: self.calendar)
        )
    }

    let calendar: Calendar
}

actor LocalHistoryReader {
    private enum Defaults {
        static let timeoutSeconds = 5
        static let maximumRows = 250_000
        static let maximumBytes: Int32 = 33_554_432
        static let progressInstructions: Int32 = 1_000
        static let maximumForkDepth = 64
    }

    static let standardLimits = OpenCodeReadLimits(
        timeout: .seconds(Defaults.timeoutSeconds),
        maximumRows: Defaults.maximumRows,
        maximumBytes: Defaults.maximumBytes,
        progressInstructions: Defaults.progressInstructions,
        maximumForkDepth: Defaults.maximumForkDepth
    )

    private let limits: OpenCodeReadLimits
    private let readRecords:
        @Sendable (URL, OpenCodeReadLimits) async throws -> OpenCodeReadSnapshot

    init(limits: OpenCodeReadLimits) {
        let reader = OpenCodeUsageReader()
        self.init(limits: limits) { url, limits in
            try await reader.read(from: url, limits: limits)
        }
    }

    init(
        limits: OpenCodeReadLimits,
        readRecords:
            @escaping @Sendable (URL, OpenCodeReadLimits) async throws -> OpenCodeReadSnapshot
    ) {
        self.limits = limits
        self.readRecords = readRecords
    }

    func selection(for url: URL) throws -> LocalSourceSelection {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        try self.validate(url)
        let bookmark = try url.bookmarkData(
            options: [.minimalBookmark, .withoutImplicitSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        return LocalSourceSelection(bookmark: bookmark, isEnabled: true)
    }

    func read(_ source: LocalSourceSelection) async throws -> LocalHistoryReadResult {
        guard source.isEnabled else {
            throw LocalStoreError.invalidLocation
        }
        var stale = false
        let url = try URL(
            resolvingBookmarkData: source.bookmark,
            options: [.withoutUI, .withoutMounting],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        try self.validate(url)
        try Task.checkCancellation()
        let renewed = try stale ? self.selection(for: url) : source
        let history = try await self.readRecords(url, self.limits)
        try Task.checkCancellation()
        return LocalHistoryReadResult(source: renewed, history: history)
    }

    func periods(
        from history: OpenCodeReadSnapshot,
        calendar: Calendar,
        now: Date
    ) throws -> LocalHistoryPeriods {
        try Task.checkCancellation()
        let aggregation = LocalHistoryAggregation(
            calendar: calendar,
            now: now,
            mapping: LocalProviderMapping(customAliases: [:])
        )
        let gaps = history.issues.map(\.rawValue).sorted()
        let thirtyDays = try aggregation.summarize(
            history.records, period: .thirtyDays, sourceGaps: gaps
        )
        return try LocalHistoryPeriods(
            today: aggregation.summarize(history.records, period: .today, sourceGaps: gaps),
            sevenDays: aggregation.summarize(history.records, period: .sevenDays, sourceGaps: gaps),
            thirtyDays: thirtyDays,
            allTime: aggregation.summarize(history.records, period: .allTime, sourceGaps: gaps),
            calendar: calendar
        )
    }

    private func validate(_ url: URL) throws {
        guard url.isFileURL, url.host == nil || url.host == "localhost" else {
            throw LocalStoreError.invalidLocation
        }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .volumeIsLocalKey])
        guard values.isRegularFile == true, values.volumeIsLocal == true else {
            throw LocalStoreError.invalidLocation
        }
    }
}
