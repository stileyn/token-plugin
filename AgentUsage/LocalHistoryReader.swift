import Foundation

struct LocalHistorySnapshot: Sendable {
    let records: [LocalUsageRecord]
    let issues: Set<String>

    func removingSourceGaps(_ gaps: Set<String>) -> Self {
        guard !gaps.isEmpty else {
            return self
        }
        return Self(records: self.records, issues: self.issues.subtracting(gaps))
    }

    func includingSourceGaps(_ gaps: Set<String>) -> Self {
        guard !gaps.isEmpty else {
            return self
        }
        return Self(records: self.records, issues: self.issues.union(gaps))
    }
}

struct LocalHistoryReadBatch: Sendable {
    let selections: [LocalHistorySource: LocalSourceList]
    let stores: [LocalHistoryStoreKey: LocalHistorySnapshot]
    let failed: [LocalHistoryStoreKey: String]
    var history: LocalHistorySnapshot
    var codexCachePlan: UUID?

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
    private let indexedCodex: CodexUsageReader?
    let codexLimits: CodexReadLimits
    private let limits: OpenCodeReadLimits
    private let readRecords:
        @Sendable ([URL], OpenCodeReadLimits) async throws -> LocalStoreReadResult
    private let readCodexRecords:
        @Sendable ([URL], CodexReadLimits) async throws -> LocalStoreReadResult

    init(limits: OpenCodeReadLimits) {
        self.init(limits: limits, cacheURL: nil)
    }

    init(limits: OpenCodeReadLimits, cacheURL: URL?) {
        let reader = OpenCodeUsageReader()
        let codex = CodexUsageReader(indexURL: cacheURL)
        self.limits = limits
        self.codexLimits = .standard
        self.indexedCodex = cacheURL == nil ? nil : codex
        self.readRecords = { urls, limits in try await reader.read(from: urls, limits: limits) }
        self.readCodexRecords = { urls, limits in try await codex.read(from: urls, limits: limits) }
    }

    init(
        limits: OpenCodeReadLimits,
        readRecords:
            @escaping @Sendable ([URL], OpenCodeReadLimits) async throws -> LocalStoreReadResult
    ) {
        let codex = CodexUsageReader(indexURL: nil)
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
        self.indexedCodex = nil
        self.limits = limits
        self.codexLimits = codexLimits
        self.readRecords = readRecords
        self.readCodexRecords = readCodexRecords
    }

    func purgeCache(_ lists: [LocalHistorySource: LocalSourceList]) async throws {
        guard let indexedCodex else {
            return
        }
        let list = lists[.codex]
        let budget = try CodexReadBudget(limits: self.codexLimits)
        var stores: Set<UUID> = []
        if list?.isLegacy == false {
            for store in list?.stores ?? [] {
                try budget.consumeFile()
                if store.isEnabled { stores.insert(store.id) }
            }
        }
        try await indexedCodex.purge(keeping: stores, limits: self.codexLimits)
        try Task.checkCancellation()
    }

    func commitCache(_ plan: UUID?) async throws {
        if let plan { try? await self.indexedCodex?.commit(plan) }
        try Task.checkCancellation()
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
        try await self.purgeCache(lists)
        return try await self.readCurrent(lists, gaps: gaps)
    }

    private func readCurrent(
        _ lists: [LocalHistorySource: LocalSourceList],
        gaps: Set<String>
    ) async throws -> LocalHistoryReadBatch {
        var plan: UUID?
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
                plan = batch.codexCachePlan ?? plan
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
            history: LocalHistorySnapshot(records: records, issues: issues),
            codexCachePlan: plan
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
        let (result, plan) = try await self.records(access, list: list, kind: kind)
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
            history: history,
            codexCachePlan: plan
        )
    }

    private func records(
        _ access: LocalHistoryStoreAccess,
        list: LocalSourceList,
        kind: LocalHistorySource
    ) async throws -> (LocalStoreReadResult, UUID?) {
        let result: LocalStoreReadResult
        var plan: UUID?
        switch kind {
        case .openCode:
            result = try await self.readRecords(access.roots, self.limits)

        case .codex:
            if !list.isLegacy, let indexedCodex {
                let owners = access.owners.compactMapValues { $0.first?.id }
                (result, plan) = try await indexedCodex.read(
                    from: access.roots,
                    stores: owners,
                    limits: self.codexLimits
                )
            } else {
                result = try await self.readCodexRecords(access.roots, self.codexLimits)
            }

        case .kimiCode:
            result = try await self.kimi.read(from: access.roots, limits: self.codexLimits)
        }
        return (result, plan)
    }

    func periods(
        from history: LocalHistorySnapshot,
        sources: [LocalHistoryStoreKey: LocalHistorySnapshot],
        calendar: Calendar,
        now: Date,
        mapping: LocalProviderMapping
    ) throws -> LocalHistoryPeriods {
        try LocalHistoryPeriods.compute(
            from: history,
            sources: sources,
            calendar: calendar,
            now: now,
            mapping: mapping
        )
    }
}
