struct OpenCodeEntry: Equatable {
    let metadata: OpenCodeMessageMetadata
    var record: LocalUsageRecord?
}

struct OpenCodeForkResolution {
    let entries: [OpenCodeEntry]
    let forks: [OpenCodeForkMetadata]
    let maximumDepth: Int

    static func merge(
        current: [OpenCodeEntry],
        legacy: [OpenCodeEntry],
        currentIDs: Set<LocalResponseIdentity>,
        issues: inout Set<OpenCodeCoverageIssue>,
        checkDeadline: () throws -> Void
    ) throws -> [OpenCodeEntry] {
        var merged = current
        var consumed: Set<LocalResponseIdentity> = []
        for (index, entry) in merged.enumerated() where entry.metadata.kind == "compaction" {
            try checkDeadline()
            let matching = legacy.filter { candidate in
                candidate.metadata.summary == true
                    && candidate.metadata.parentID == entry.metadata.id
                    && candidate.metadata.sessionID == entry.metadata.sessionID
            }
            guard let candidate = matching.first else { continue }
            if matching.allSatisfy({ $0 == candidate }), let record = candidate.record {
                consumed.insert(try candidate.metadata.identity)
                if let currentRecord = entry.record, currentRecord.tokens != record.tokens {
                    issues.insert(.conflictingMigration)
                    merged[index].record = nil
                } else if entry.record == nil {
                    merged[index].record = record
                }
            } else {
                issues.insert(.conflictingMigration)
                consumed.formUnion(try matching.map { try $0.metadata.identity })
            }
        }
        merged.append(
            contentsOf: try legacy.filter { entry in
                let identity = try entry.metadata.identity
                return !currentIDs.contains(identity) && !consumed.contains(identity)
            }
        )
        return merged
    }

    func resolve(checkDeadline: () throws -> Void) throws -> OpenCodeReadSnapshot {
        var issues: Set<OpenCodeCoverageIssue> = []
        let coalesced = try self.coalesce(issues: &issues, check: checkDeadline)
        let sessions = Dictionary(grouping: self.entries) { $0.metadata.sessionID }
        let admitted = try Set(coalesced.map { try $0.metadata.identity })
        let definitions = try self.definitions(issues: &issues, check: checkDeadline)
        var records: [LocalResponseIdentity: LocalUsageRecord] = [:]
        var disputed: Set<LocalResponseIdentity> = []
        for entry in coalesced {
            try checkDeadline()
            guard entry.metadata.kind == "assistant" || entry.metadata.kind == "compaction" else {
                continue
            }
            guard
                let original = try self.original(
                    entry,
                    sessions: sessions,
                    admitted: admitted,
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

    private func coalesce(
        issues: inout Set<OpenCodeCoverageIssue>,
        check: () throws -> Void
    ) throws -> [OpenCodeEntry] {
        var groups: [LocalResponseIdentity: [OpenCodeEntry]] = [:]
        for entry in self.entries {
            try check()
            groups[try entry.metadata.identity, default: []].append(entry)
        }
        var unique: [OpenCodeEntry] = []
        for copies in groups.values {
            try check()
            guard let first = copies.first else { continue }
            let identical = try copies.allSatisfy { copy in
                try check()
                return copy == first
            }
            if identical { unique.append(first) } else { issues.insert(.invalidRecord) }
        }
        return unique
    }

    private func definitions(
        issues: inout Set<OpenCodeCoverageIssue>,
        check: () throws -> Void
    ) throws -> [String: [OpenCodeForkMetadata]] {
        var definitions = Dictionary(grouping: self.forks, by: \.sessionID)
        for (session, copies) in definitions {
            try check()
            guard let first = copies.first else { continue }
            let identical = try copies.allSatisfy { copy in
                try check()
                return copy == first
            }
            if identical {
                definitions[session] = [first]
            } else {
                issues.insert(.uncertainFork)
            }
        }
        return definitions
    }

    private func original(
        _ entry: OpenCodeEntry,
        sessions: [String: [OpenCodeEntry]],
        admitted: Set<LocalResponseIdentity>,
        definitions: [String: [OpenCodeForkMetadata]],
        checkDeadline: () throws -> Void
    ) throws -> OpenCodeEntry? {
        var current = entry
        var visited: Set<String> = []
        for _ in 0..<self.maximumDepth {
            try checkDeadline()
            let sessionID = current.metadata.sessionID
            guard admitted.contains(try current.metadata.identity),
                visited.insert(sessionID).inserted
            else {
                return nil
            }
            guard let matches = definitions[sessionID] else {
                return current
            }
            guard matches.count == 1, let fork = matches.first,
                let parent = sessions[fork.parentSessionID],
                let boundary = parent.first(where: { $0.metadata.id == fork.boundaryID }),
                let boundarySequence = boundary.metadata.sequence,
                parent.filter({ $0.metadata.id == fork.boundaryID }).allSatisfy({ candidate in
                    candidate.metadata.sequence == boundarySequence
                }),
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
            guard let original = originals.first, originals.allSatisfy({ $0 == original }),
                current.metadata.matchesInherited(original.metadata)
            else {
                return nil
            }
            current = original
        }
        return nil
    }
}
