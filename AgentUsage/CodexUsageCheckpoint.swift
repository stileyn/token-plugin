import Foundation

struct CodexCollectedUsage: Sendable {
    let observations: [CodexUsageObservation]
    let issues: Set<String>
    let files: [String: CodexCachedFile]
    let names: Set<String>
    let completeListing: Bool
}

struct CodexIndexedScan: Sendable {
    let observations: [CodexUsageObservation]
    let issues: Set<String>
    let checkpoint: CodexCachedFile
}

final class CodexUsageCheckpoint {
    private let compressed: Bool
    private let usage: CodexFileUsage
    private var prefix: [CodexUsageObservation] = []
    private var prefixIssues: Set<String> = []
    private var records = 0
    private var expanded = 0
    private var savedCount = 0
    private var savedRecords = 0
    private var savedExpanded = 0
    private var savedIssues: Set<String> = []
    private var savedState: CodexUsageResumeState
    private(set) var offset = 0

    init(compressed: Bool) {
        self.compressed = compressed
        self.usage = CodexFileUsage(isArchive: compressed)
        self.savedState = self.usage.resumeState
    }

    func restore(_ cached: CodexCachedFile, budget: CodexReadBudget) throws {
        try budget.consumeOutput(cached.expandedBytes)
        for _ in 0..<cached.records { try budget.consumeRecord() }
        self.prefix = try cached.observations.map { entry in
            try budget.check()
            return try entry.observation()
        }
        self.prefixIssues = cached.issues
        self.usage.restore(cached.state)
        self.savedState = cached.state
        self.records = cached.records
        self.expanded = cached.expandedBytes
        self.savedRecords = self.records
        self.savedExpanded = self.expanded
        self.savedIssues = cached.issues
        self.offset = cached.offset
    }

    func consume(_ data: Data, terminated: Bool) {
        self.usage.consume(data)
        self.records += 1
        self.expanded += data.count + (terminated ? 1 : 0)
        if terminated || self.compressed {
            self.savedState = self.usage.resumeState
            self.savedCount = self.usage.observations.count
            self.savedRecords = self.records
            self.savedExpanded = self.expanded
            self.savedIssues = self.prefixIssues.union(self.usage.issues)
        }
    }

    func scan(_ cached: CodexCachedFile) -> CodexIndexedScan {
        CodexIndexedScan(
            observations: self.prefix + self.usage.observations,
            issues: self.prefixIssues.union(self.usage.issues),
            checkpoint: cached
        )
    }

    func finish(
        stamp: CodexFileStamp,
        offset: Int,
        digest: String,
        limits: CodexReadLimits
    ) -> CodexIndexedScan {
        let observations = self.prefix + self.usage.observations.prefix(self.savedCount)
        let checkpoint = CodexCachedFile(
            version: CodexCachedFile.parserVersion,
            maximumRecordBytes: limits.maximumRecordBytes,
            maximumWindowLog: limits.maximumWindowLog,
            stamp: stamp,
            offset: offset,
            digest: digest,
            expandedBytes: self.savedExpanded,
            records: self.savedRecords,
            state: self.savedState,
            observations: observations.map(CodexCachedObservation.init),
            issues: self.savedIssues
        )
        return self.scan(checkpoint)
    }
}
