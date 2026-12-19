struct OpenCodeEntry {
    let metadata: OpenCodeMessageMetadata
    var record: LocalUsageRecord?
}

struct OpenCodeForkResolution {
    let entries: [OpenCodeEntry]
    let forks: [OpenCodeForkMetadata]
    let maximumDepth: Int

    func resolve(checkDeadline: () throws -> Void) throws -> OpenCodeReadSnapshot {
        var issues: Set<OpenCodeCoverageIssue> = []
        let sessions = Dictionary(grouping: self.entries) { $0.metadata.sessionID }
        let definitions = Dictionary(grouping: self.forks, by: \.sessionID)
        var records: [LocalResponseIdentity: LocalUsageRecord] = [:]
        var disputed: Set<LocalResponseIdentity> = []
        for entry in self.entries {
            try checkDeadline()
            guard entry.metadata.kind == "assistant" || entry.metadata.kind == "compaction" else {
                continue
            }
            guard
                let original = try self.original(
                    entry,
                    sessions: sessions,
                    definitions: definitions,
                    checkDeadline: checkDeadline
                )
            else {
                issues.insert(.uncertainFork)
                continue
            }
            if let record = original.record {
                if let existing = records[record.identity], existing != record {
                    issues.insert(.invalidRecord)
                    records.removeValue(forKey: record.identity)
                    disputed.insert(record.identity)
                } else if !disputed.contains(record.identity) {
                    records[record.identity] = record
                }
            } else if original.metadata.kind == "compaction" {
                issues.insert(.missingCompactionUsage)
            }
        }
        return OpenCodeReadSnapshot(
            records: Array(records.values),
            issues: issues
        )
    }

    private func original(
        _ entry: OpenCodeEntry,
        sessions: [String: [OpenCodeEntry]],
        definitions: [String: [OpenCodeForkMetadata]],
        checkDeadline: () throws -> Void
    ) throws -> OpenCodeEntry? {
        var current = entry
        var visited: Set<String> = []
        for _ in 0..<self.maximumDepth {
            try checkDeadline()
            let sessionID = current.metadata.sessionID
            guard visited.insert(sessionID).inserted else {
                return nil
            }
            guard let matches = definitions[sessionID] else {
                return current
            }
            guard matches.count == 1, let fork = matches.first,
                let parent = sessions[fork.parentSessionID],
                let boundary = parent.first(where: { $0.metadata.id == fork.boundaryID }),
                let boundarySequence = boundary.metadata.sequence,
                let sequence = current.metadata.sequence,
                fork.boundaryType == "before" || fork.boundaryType == "through"
            else {
                return nil
            }
            let copiedSequences = parent.compactMap(\.metadata.sequence).filter { candidate in
                fork.boundaryType == "before"
                    ? candidate < boundarySequence : candidate <= boundarySequence
            }
            guard let cutoff = copiedSequences.max(), sequence <= cutoff else {
                return current
            }
            let originals = parent.filter { $0.metadata.sequence == sequence }
            guard originals.count == 1, let original = originals.first,
                current.metadata.matchesInherited(original.metadata)
            else {
                return nil
            }
            current = original
        }
        return nil
    }
}
