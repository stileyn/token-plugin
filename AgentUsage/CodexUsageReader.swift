import Foundation

struct CodexReadSnapshot: Sendable {
    let records: [LocalUsageRecord]
    let issues: Set<String>
}

actor CodexUsageReader {
    private let volumeIsLocal: @Sendable (URL) throws -> Bool
    private let readStream:
        @Sendable (URL, Bool, CodexReadBudget, @escaping (Data) throws -> Void) throws -> Void

    init() {
        self.init(volumeIsLocal: Self.nativeVolumeIsLocal, readStream: Self.readNativeStream)
    }

    init(
        volumeIsLocal: @escaping @Sendable (URL) throws -> Bool,
        readStream:
            @escaping @Sendable (
                URL, Bool, CodexReadBudget, @escaping (Data) throws -> Void
            ) throws -> Void
    ) {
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

    func read(from roots: [URL], limits: CodexReadLimits) throws -> LocalStoreReadResult {
        let budget = try CodexReadBudget(limits: limits)
        var observations: [CodexUsageObservation] = []
        var members: [URL: Set<LocalResponseIdentity>] = [:]
        var issues: [URL: Set<String>] = [:]
        var failed: [URL: String] = [:]
        for (index, root) in roots.enumerated() {
            try budget.consumeFile()
            guard members[root] == nil else { continue }
            do {
                let result = try self.collect(from: root, budget: budget)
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
                failed[root] = "Codex store \(index + 1) history unavailable"
            }
        }
        let gaps = issues.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        let resolved = try CodexUsageResolution(budget: budget).resolve(observations, issues: gaps)
        let history = LocalHistorySnapshot(records: resolved.records, issues: resolved.issues)
        return try LocalStoreReadResult(
            history: history, members: members, issues: issues, failed: failed, check: budget.check
        )
    }

    private func collect(
        from root: URL, budget: CodexReadBudget
    ) throws -> (observations: [CodexUsageObservation], issues: Set<String>) {
        var issues: Set<String> = []
        let files = try self.files(in: root, budget: budget, issues: &issues)
        var observations: [CodexUsageObservation] = []
        for url in files.sorted(by: { $0.path < $1.path }) {
            try budget.check()
            let compressed = url.pathExtension == "zst"
            let usage = CodexFileUsage(isArchive: compressed)
            do {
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
        return (observations, issues)
    }

    private func files(
        in root: URL, budget: CodexReadBudget, issues: inout Set<String>
    ) throws -> [URL] {
        guard root.isFileURL, root.host == nil || root.host == "localhost" else {
            throw CodexReadError.invalidLocation
        }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .volumeIsLocalKey]
        let values = try root.resourceValues(forKeys: keys)
        guard values.isDirectory == true, values.isSymbolicLink != true,
            try self.volumeIsLocal(root)
        else { throw CodexReadError.invalidLocation }
        var files: [URL] = []
        var foundDirectory = false
        for name in ["sessions", "archived_sessions"] {
            let directory = root.appendingPathComponent(name, isDirectory: true)
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }
            let attributes = try directory.resourceValues(forKeys: keys)
            guard attributes.isDirectory == true, attributes.isSymbolicLink != true else {
                issues.insert("Codex invalid history directory")
                continue
            }
            foundDirectory = true
            guard try self.volumeIsLocal(directory) else {
                issues.insert("Codex remote history excluded")
                continue
            }
            let entries = try self.enumerate(directory, keys: keys, budget: budget, issues: &issues)
            files.append(contentsOf: entries)
        }
        guard foundDirectory else { throw CodexReadError.invalidLocation }
        return files
    }

    private func enumerate(
        _ directory: URL,
        keys: Set<URLResourceKey>,
        budget: CodexReadBudget,
        issues: inout Set<String>
    ) throws -> [URL] {
        var files: [URL] = []
        var enumerationFailed = false
        guard
            let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in
                    enumerationFailed = true
                    return false
                }
            )
        else { throw CodexReadError.invalidLocation }
        while let url = enumerator.nextObject() as? URL {
            try budget.consumeFile()
            guard try self.volumeIsLocal(url) else {
                enumerator.skipDescendants()
                issues.insert("Codex remote history excluded")
                continue
            }
            let entry = try url.resourceValues(forKeys: keys)
            if entry.isSymbolicLink == true {
                enumerator.skipDescendants()
                issues.insert("Codex symbolic link excluded")
                continue
            }
            guard entry.isDirectory != true else { continue }
            if url.lastPathComponent.hasSuffix(".jsonl") {
                files.append(url)
            } else if url.lastPathComponent.hasSuffix(".jsonl.zst") {
                files.append(url)
            }
        }
        guard !enumerationFailed else { throw CodexReadError.invalidLocation }
        return files
    }
}
