import Foundation

struct LocalHistorySnapshot: Sendable {
    let records: [LocalUsageRecord]
    let issues: Set<String>
}

struct LocalHistoryReadBatch: Sendable {
    let selections: [LocalHistorySource: LocalSourceList]
    let stores: [LocalHistoryStoreKey: LocalHistorySnapshot]
    let failed: [LocalHistoryStoreKey: String]
    let history: LocalHistorySnapshot

    var storeIssues: [LocalHistoryStoreKey: String] {
        var issues = self.failed
        for (key, source) in self.stores where !source.issues.isEmpty {
            issues[key] = source.issues.sorted().joined(separator: ", ")
        }
        return issues
    }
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
    private let limits: OpenCodeReadLimits
    private let readRecords:
        @Sendable ([URL], OpenCodeReadLimits) async throws -> LocalStoreReadResult
    private let readCodexRecords:
        @Sendable ([URL], CodexReadLimits) async throws -> LocalStoreReadResult

    init(limits: OpenCodeReadLimits) {
        let reader = OpenCodeUsageReader()
        self.init(limits: limits) { urls, limits in
            try await reader.read(from: urls, limits: limits)
        }
    }

    init(
        limits: OpenCodeReadLimits,
        readRecords:
            @escaping @Sendable ([URL], OpenCodeReadLimits) async throws -> LocalStoreReadResult
    ) {
        let codex = CodexUsageReader()
        self.init(
            limits: limits,
            codexLimits: .standard,
            readRecords: readRecords
        ) { urls, limits in
            try await codex.read(from: urls, limits: limits)
        }
    }

    init(
        limits: OpenCodeReadLimits,
        codexLimits: CodexReadLimits,
        readRecords:
            @escaping @Sendable ([URL], OpenCodeReadLimits) async throws -> LocalStoreReadResult,
        readCodexRecords:
            @escaping @Sendable ([URL], CodexReadLimits) async throws -> LocalStoreReadResult
    ) {
        self.limits = limits
        self.codexLimits = codexLimits
        self.readRecords = readRecords
        self.readCodexRecords = readCodexRecords
    }

    func prepare(
        _ url: URL,
        kind: LocalHistorySource,
        stores: [LocalHistoryStore]
    ) throws -> LocalHistoryStore {
        let access = try LocalHistoryStoreAccess(
            stores: stores,
            kind: kind,
            limits: self.codexLimits,
            additional: [url]
        )
        return try access.prepare(url)
    }

    func prepare(
        _ candidate: LocalDiscoveryCandidate,
        discovery: LocalSourceDiscovery,
        stores: [LocalHistoryStore]
    ) async throws -> LocalHistoryStore {
        let url = try await discovery.revalidate(candidate, limits: self.codexLimits)
        try Task.checkCancellation()
        let choice = try self.prepare(url, kind: candidate.source, stores: stores)
        _ = try await discovery.revalidate(candidate, limits: self.codexLimits)
        try Task.checkCancellation()
        return choice
    }

    func locations(
        _ lists: [LocalHistorySource: LocalSourceList]
    ) throws -> (locations: [LocalHistoryStoreKey: URL], issues: Set<LocalDiscoveryIssue>) {
        let budget = try CodexReadBudget(limits: self.codexLimits)
        var locations: [LocalHistoryStoreKey: URL] = [:]
        var issues: Set<LocalDiscoveryIssue> = []
        for kind in LocalHistorySource.allCases {
            for store in lists[kind]?.stores ?? [] {
                try budget.consumeFile()
                do {
                    let result = try LocalHistoryStoreAccess.resolveBookmark(store.bookmark)
                    locations[LocalHistoryStoreKey(kind: kind, id: store.id)] = result.url
                } catch { issues.insert(.unavailable) }
            }
        }
        return (locations, issues)
    }

    func readSources(
        _ lists: [LocalHistorySource: LocalSourceList],
        cached: LocalHistorySnapshot?,
        gaps: Set<String>
    ) async throws -> LocalHistoryReadBatch {
        try Task.checkCancellation()
        if let cached {
            return LocalHistoryReadBatch(
                selections: lists,
                stores: [:],
                failed: [:],
                history: cached
            )
        }
        var selections = lists
        var stores: [LocalHistoryStoreKey: LocalHistorySnapshot] = [:]
        var failed: [LocalHistoryStoreKey: String] = [:]
        var records: [LocalUsageRecord] = []
        var issues = gaps
        for kind in LocalHistorySource.allCases {
            try Task.checkCancellation()
            guard let list = lists[kind], list.stores.contains(where: \.isEnabled) else { continue }
            do {
                let batch = try await self.readGroup(list, kind: kind)
                try Task.checkCancellation()
                selections[kind] = batch.selections[kind]
                stores.merge(batch.stores) { _, latest in latest }
                failed.merge(batch.failed) { _, latest in latest }
                records.append(contentsOf: batch.history.records)
                issues.formUnion(batch.history.issues)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                let limited =
                    error as? CodexReadError == .limitExceeded
                    || error as? LocalStoreError == .deadline
                    || error as? LocalStoreError == .budgetExceeded
                let reason =
                    limited
                    ? "\(kind.rawValue) read limit reached" : "\(kind.rawValue) history unavailable"
                for store in list.stores where store.isEnabled {
                    failed[LocalHistoryStoreKey(kind: kind, id: store.id)] = reason
                }
                issues.insert(reason)
            }
        }
        return LocalHistoryReadBatch(
            selections: selections,
            stores: stores,
            failed: failed,
            history: LocalHistorySnapshot(records: records, issues: issues)
        )
    }

    private func readGroup(
        _ list: LocalSourceList,
        kind: LocalHistorySource
    ) async throws -> LocalHistoryReadBatch {
        let access = try LocalHistoryStoreAccess(
            stores: list.stores,
            kind: kind,
            limits: self.codexLimits,
            additional: []
        )
        let renewed = list.stores.map { access.renewed[$0.id] ?? $0 }
        let selection = try LocalSourceList(stores: renewed, isLegacy: list.isLegacy)
        guard !access.roots.isEmpty else {
            return LocalHistoryReadBatch(
                selections: [kind: selection],
                stores: [:],
                failed: access.failed,
                history: LocalHistorySnapshot(records: [], issues: Set(access.failed.values))
            )
        }
        let result: LocalStoreReadResult
        switch kind {
        case .openCode:
            result = try await self.readRecords(access.roots, self.limits)

        case .codex:
            result = try await self.readCodexRecords(access.roots, self.codexLimits)

        case .kimiCode:
            result = try await self.kimi.read(from: access.roots, limits: self.codexLimits)
        }
        try Task.checkCancellation()
        var stores: [LocalHistoryStoreKey: LocalHistorySnapshot] = [:]
        var failed = access.failed
        for (url, snapshot) in result.stores {
            for key in access.owners[url] ?? [] { stores[key] = snapshot }
        }
        for url in result.failed.keys {
            for key in access.owners[url] ?? [] {
                guard let index = list.stores.firstIndex(where: { $0.id == key.id }) else {
                    continue
                }
                failed[key] = "\(kind.rawValue) store \(index + 1) history unavailable"
            }
        }
        let history = LocalHistorySnapshot(
            records: result.history.records,
            issues: result.coverageIssues.union(failed.values)
        )
        return LocalHistoryReadBatch(
            selections: [kind: selection],
            stores: stores,
            failed: failed,
            history: history
        )
    }

    func periods(
        from history: LocalHistorySnapshot,
        sources: [LocalHistoryStoreKey: LocalHistorySnapshot],
        calendar: Calendar,
        now: Date
    ) throws -> LocalHistoryPeriods {
        try LocalHistoryPeriods.compute(
            from: history,
            sources: sources,
            calendar: calendar,
            now: now
        )
    }
}
