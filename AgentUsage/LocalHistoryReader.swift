import Foundation

struct LocalHistorySnapshot: Sendable {
    let records: [LocalUsageRecord]
    let issues: Set<String>
}

struct LocalHistoryReadResult: Sendable {
    let source: LocalSourceSelection
    let history: LocalHistorySnapshot
}

struct LocalHistoryPeriods: Sendable {
    let today: LocalPeriodSummary
    let sevenDays: LocalPeriodSummary
    let thirtyDays: LocalPeriodSummary
    let allTime: LocalPeriodSummary
    let sourceSummaries: [LocalHistorySource: LocalSourceSummary]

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

    private let kimi = KimiUsageReader()
    private let codexLimits: CodexReadLimits
    private let readCodexRecords: @Sendable (URL, CodexReadLimits) async throws -> CodexReadSnapshot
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
        let codex = CodexUsageReader()
        self.init(limits: limits, codexLimits: .standard, readRecords: readRecords) { url, limits in
            try await codex.read(from: url, limits: limits)
        }
    }

    init(
        limits: OpenCodeReadLimits,
        codexLimits: CodexReadLimits,
        readRecords:
            @escaping @Sendable (URL, OpenCodeReadLimits) async throws -> OpenCodeReadSnapshot,
        readCodexRecords:
            @escaping @Sendable (URL, CodexReadLimits) async throws -> CodexReadSnapshot
    ) {
        self.limits = limits
        self.codexLimits = codexLimits
        self.readRecords = readRecords
        self.readCodexRecords = readCodexRecords
    }

    func selection(for url: URL, source: LocalHistorySource) throws -> LocalSourceSelection {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        try self.validate(url, source: source)
        let bookmark = try url.bookmarkData(
            options: [.minimalBookmark, .withoutImplicitSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        return LocalSourceSelection(bookmark: bookmark, isEnabled: true)
    }

    func read(
        _ source: LocalSourceSelection, kind: LocalHistorySource
    ) async throws -> LocalHistoryReadResult {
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
        try self.validate(url, source: kind)
        try Task.checkCancellation()
        let renewed = try stale ? self.selection(for: url, source: kind) : source
        let history: LocalHistorySnapshot
        switch kind {
        case .openCode:
            let result = try await self.readRecords(url, self.limits)
            let issues = Set(result.issues.map(\.rawValue))
            history = LocalHistorySnapshot(records: result.records, issues: issues)

        case .codex:
            let result = try await self.readCodexRecords(url, self.codexLimits)
            history = LocalHistorySnapshot(records: result.records, issues: result.issues)

        case .kimiCode:
            history = try await self.kimi.read(from: url, limits: self.codexLimits)
        }
        try Task.checkCancellation()
        return LocalHistoryReadResult(source: renewed, history: history)
    }

    func periods(
        from history: LocalHistorySnapshot,
        sources: [LocalHistorySource: LocalHistorySnapshot],
        calendar: Calendar,
        now: Date
    ) throws -> LocalHistoryPeriods {
        try Task.checkCancellation()
        let aggregation = LocalHistoryAggregation(
            calendar: calendar,
            now: now,
            mapping: LocalProviderMapping(customAliases: [:])
        )
        let gaps = history.issues.sorted()
        let thirtyDays = try aggregation.summarize(
            history.records, period: .thirtyDays, sourceGaps: gaps
        )
        let allTime = try aggregation.summarize(history.records, period: .allTime, sourceGaps: gaps)
        let summaries = try self.sourceSummaries(
            from: sources, allTime: allTime, mergedIssues: history.issues
        )
        return try LocalHistoryPeriods(
            today: aggregation.summarize(history.records, period: .today, sourceGaps: gaps),
            sevenDays: aggregation.summarize(history.records, period: .sevenDays, sourceGaps: gaps),
            thirtyDays: thirtyDays,
            allTime: allTime,
            sourceSummaries: summaries,
            calendar: calendar
        )
    }

    private func sourceSummaries(
        from sources: [LocalHistorySource: LocalHistorySnapshot],
        allTime: LocalPeriodSummary,
        mergedIssues: Set<String>
    ) throws -> [LocalHistorySource: LocalSourceSummary] {
        try Task.checkCancellation()
        guard !sources.isEmpty else {
            return [:]
        }
        let models = Dictionary(grouping: allTime.models) { $0.key.client }
        let dataGaps = Set(allTime.gaps).subtracting(mergedIssues)
        var summaries: [LocalHistorySource: LocalSourceSummary] = [:]
        for (kind, source) in sources {
            let client = kind.client
            let tokens = try LocalTokenUsage.checkedSum((models[client] ?? []).map(\.tokens))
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

    private func validate(_ url: URL, source: LocalHistorySource) throws {
        guard url.isFileURL, url.host == nil || url.host == "localhost" else {
            throw LocalStoreError.invalidLocation
        }
        let values = try url.resourceValues(forKeys: [
            .isRegularFileKey, .isDirectoryKey, .volumeIsLocalKey,
        ])
        let expectedType = source == .openCode ? values.isRegularFile : values.isDirectory
        guard expectedType == true, values.volumeIsLocal == true else {
            throw LocalStoreError.invalidLocation
        }
    }
}
