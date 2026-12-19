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

    @MainActor
    static func project(
        _ history: LocalHistorySnapshot,
        sources: [LocalHistorySource: LocalHistorySnapshot],
        reader: LocalHistoryReader,
        current: @MainActor () -> (calendar: Calendar, now: Date)
    ) async throws -> Self {
        while !Task.isCancelled {
            let context = current()
            let result = try await reader.periods(
                from: history, sources: sources, calendar: context.calendar, now: context.now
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
}

struct LocalHistoryReadBatch: Sendable {
    let selections: [LocalHistorySource: LocalSourceSelection]
    let sources: [LocalHistorySource: LocalHistorySnapshot]
    let failed: Set<LocalHistorySource>
    let history: LocalHistorySnapshot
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
            let result = try await reader.read(from: [url], limits: limits)
            guard !result.stores.isEmpty else { throw LocalStoreError.readFailed }
            let values = result.history.issues.compactMap(OpenCodeCoverageIssue.init(rawValue:))
            let issues = Set(values)
            return OpenCodeReadSnapshot(records: result.history.records, issues: issues)
        }
    }

    init(
        limits: OpenCodeReadLimits,
        readRecords:
            @escaping @Sendable (URL, OpenCodeReadLimits) async throws -> OpenCodeReadSnapshot
    ) {
        let codex = CodexUsageReader()
        self.init(limits: limits, codexLimits: .standard, readRecords: readRecords) { url, limits in
            let result = try await codex.read(from: [url], limits: limits)
            return CodexReadSnapshot(records: result.history.records, issues: result.history.issues)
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
            let result = try await self.kimi.read(from: [url], limits: self.codexLimits)
            history = result.history
        }
        try Task.checkCancellation()
        return LocalHistoryReadResult(source: renewed, history: history)
    }

    func readSources(
        _ selections: [LocalHistorySource: LocalSourceSelection],
        additionalGap: String?,
        cached: LocalHistorySnapshot?
    ) async throws -> LocalHistoryReadBatch {
        try Task.checkCancellation()
        if let cached {
            return LocalHistoryReadBatch(selections: [:], sources: [:], failed: [], history: cached)
        }
        var renewed: [LocalHistorySource: LocalSourceSelection] = [:]
        var sources: [LocalHistorySource: LocalHistorySnapshot] = [:]
        var failed: Set<LocalHistorySource> = []
        var gaps = Set(additionalGap.map { [$0] } ?? [])
        for kind in LocalHistorySource.allCases {
            try Task.checkCancellation()
            guard let selected = selections[kind], selected.isEnabled else { continue }
            do {
                let result = try await self.read(selected, kind: kind)
                try Task.checkCancellation()
                renewed[kind] = result.source
                sources[kind] = result.history
                gaps.formUnion(result.history.issues)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                failed.insert(kind)
                gaps.insert(
                    error as? CodexReadError == .limitExceeded
                        ? "\(kind.rawValue) read limit reached"
                        : "\(kind.rawValue) history unavailable"
                )
            }
        }
        let history = LocalHistorySnapshot(records: sources.values.flatMap(\.records), issues: gaps)
        return LocalHistoryReadBatch(
            selections: renewed, sources: sources, failed: failed, history: history
        )
    }

    func prepare(
        _ candidate: LocalDiscoveryCandidate, discovery: LocalSourceDiscovery
    ) async throws -> LocalSourceSelection {
        let url = try await discovery.revalidate(candidate, limits: self.codexLimits)
        try Task.checkCancellation()
        let selection = try self.selection(for: url, source: candidate.source)
        _ = try await discovery.revalidate(candidate, limits: self.codexLimits)
        try Task.checkCancellation()
        return selection
    }

    func discoveryApprovals(
        _ selections: [LocalHistorySource: LocalSourceSelection]
    ) throws -> (locations: [LocalDiscoveryLocation], issues: Set<LocalDiscoveryIssue>) {
        var locations: [LocalDiscoveryLocation] = []
        var issues: Set<LocalDiscoveryIssue> = []
        for kind in LocalHistorySource.allCases {
            try Task.checkCancellation()
            guard let selected = selections[kind] else { continue }
            do {
                var stale = false
                let url = try URL(
                    resolvingBookmarkData: selected.bookmark,
                    options: [.withoutUI, .withoutMounting],
                    relativeTo: nil,
                    bookmarkDataIsStale: &stale
                )
                let location = LocalDiscoveryLocation(
                    source: kind, label: "Current choice", url: url.resolvingSymlinksInPath()
                )
                locations.append(location)
            } catch { issues.insert(.unavailable) }
        }
        return (locations, issues)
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
