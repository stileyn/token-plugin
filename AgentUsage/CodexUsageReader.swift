import Foundation

struct CodexReadSnapshot: Sendable {
    let records: [LocalUsageRecord]
    let issues: Set<String>
}

actor CodexUsageReader {
    private let indexURL: URL?
    private var staged: CodexStagedIndex?
    private let volumeIsLocal: @Sendable (URL) throws -> Bool
    private let readStream:
        @Sendable (URL, Bool, CodexReadBudget, @escaping (Data) throws -> Void) throws -> Void

    init() {
        self.init(indexURL: nil)
    }

    init(indexURL: URL?) {
        self.indexURL = indexURL
        self.volumeIsLocal = Self.nativeVolumeIsLocal
        self.readStream = Self.readNativeStream
    }

    init(
        volumeIsLocal: @escaping @Sendable (URL) throws -> Bool,
        readStream:
            @escaping @Sendable (
                URL, Bool, CodexReadBudget, @escaping (Data) throws -> Void
            ) throws -> Void
    ) {
        self.indexURL = nil
        self.volumeIsLocal = volumeIsLocal
        self.readStream = readStream
    }

    static func nativeVolumeIsLocal(_ url: URL) throws -> Bool {
        try url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal == true
    }

    static func readNativeStream(
        _ url: URL,
        compressed: Bool,
        budget: CodexReadBudget,
        consume: @escaping (Data) throws -> Void
    ) throws {
        try CodexJSONLStream(budget: budget).read(url, compressed: compressed, consume: consume)
    }

    func commit(_ id: UUID) throws {
        try Task.checkCancellation()
        guard let staged = self.staged, staged.id == id else {
            return
        }
        self.staged = nil
        if let indexURL {
            try CodexHistoryIndex(url: indexURL, budget: staged.budget).commit(staged.deltas)
        }
        try Task.checkCancellation()
    }

    func purge(keeping stores: Set<UUID>, limits: CodexReadLimits) throws {
        self.staged = nil
        guard let indexURL, FileManager.default.fileExists(atPath: indexURL.path) else {
            return
        }
        let budget = try CodexReadBudget(limits: limits)
        do {
            try CodexHistoryIndex(url: indexURL, budget: budget).retain(stores)
        } catch {
            try Task.checkCancellation()
            CodexIndexDatabase.discard(indexURL)
        }
        try Task.checkCancellation()
    }

    func read(from roots: [URL], limits: CodexReadLimits) throws -> LocalStoreReadResult {
        try self.read(from: roots, stores: [:], limits: limits).result
    }

    func read(
        from roots: [URL],
        stores: [URL: UUID],
        limits: CodexReadLimits
    ) throws -> (result: LocalStoreReadResult, plan: UUID?) {
        self.staged = nil
        let budget = try CodexReadBudget(limits: limits)
        let index =
            stores.isEmpty
            ? nil
            : self.indexURL.flatMap { cacheURL in
                try? CodexHistoryIndex(url: cacheURL, budget: budget)
            }
        var deltas: [CodexIndexDelta] = []
        var observations: [CodexUsageObservation] = []
        var members: [URL: Set<LocalResponseIdentity>] = [:]
        var issues: [URL: Set<String>] = [:]
        var failed: [URL: String] = [:]
        for (ordinal, root) in roots.enumerated() {
            try budget.consumeFile()
            guard members[root] == nil else { continue }
            do {
                let scope = try stores[root].map { try CodexIndexScope(root: root, storeID: $0) }
                let result = try self.collect(
                    from: root, scope: scope, index: index, budget: budget
                )
                if let scope, result.completeListing {
                    deltas.append(
                        CodexIndexDelta(scope: scope, files: result.files, names: result.names)
                    )
                }
                observations.append(contentsOf: result.observations)
                let identities = try result.observations.map { observation in
                    try budget.check()
                    return observation.record.identity
                }
                members[root] = Set(identities)
                issues[root] = result.issues
            } catch is CancellationError {
                throw CancellationError()
            } catch CodexReadError.limitExceeded {
                throw CodexReadError.limitExceeded
            } catch {
                failed[root] = "Codex store \(ordinal + 1) history unavailable"
            }
        }
        let resolved = try CodexUsageResolution(budget: budget).resolve(observations, issues: [])
        let history = LocalHistorySnapshot(records: resolved.records, issues: resolved.issues)
        let result = try LocalStoreReadResult(
            resolved: history, members: members, issues: issues, failed: failed, check: budget.check
        )
        let plan = index == nil || stores.isEmpty ? nil : UUID()
        if let plan { self.staged = CodexStagedIndex(id: plan, deltas: deltas, budget: budget) }
        return (result, plan)
    }

    private func collect(
        from root: URL,
        scope: CodexIndexScope?,
        index: CodexHistoryIndex?,
        budget: CodexReadBudget
    ) throws -> CodexCollectedUsage {
        var issues: Set<String> = []
        let files = try CodexHistoryFiles(volumeIsLocal: self.volumeIsLocal).files(
            in: root,
            budget: budget,
            issues: &issues
        )
        let completeListing = issues.isEmpty
        var observations: [CodexUsageObservation] = []
        var checkpoints: [String: CodexCachedFile] = [:]
        var names: Set<String> = []
        for url in files.sorted(by: { $0.path < $1.path }) {
            try budget.check()
            let compressed = url.pathExtension == "zst"
            let usage = CodexFileUsage(isArchive: compressed)
            do {
                if let scope, let index {
                    let name = try CodexHistoryFiles.key(url, root: root)
                    names.insert(name)
                    let cached = index.cached(scope: scope, name: name, compressed: compressed)
                    let scan = try CodexJSONLStream(budget: budget).indexed(url, cached: cached)
                    observations.append(contentsOf: scan.observations)
                    issues.formUnion(scan.issues)
                    if cached != scan.checkpoint { checkpoints[name] = scan.checkpoint }
                    continue
                }
                try self.readStream(url, compressed, budget, usage.consume)
            } catch is CancellationError {
                throw CancellationError()
            } catch CodexReadError.limitExceeded {
                throw CodexReadError.limitExceeded
            } catch CodexReadError.fileLimitExceeded {
                issues.insert("Codex file limit reached")
                continue
            } catch CodexReadError.changedSource {
                issues.insert("Codex history changed during read")
                continue
            } catch {
                issues.insert("Codex unreadable or damaged history")
                continue
            }
            observations.append(contentsOf: usage.observations)
            issues.formUnion(usage.issues)
        }
        return CodexCollectedUsage(
            observations: observations,
            issues: issues,
            files: checkpoints,
            names: names,
            completeListing: completeListing
        )
    }
}
