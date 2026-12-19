private struct CodexLegacyBridge: Hashable {
    let thread: String
    let cumulative: CodexTokenCounters
    let last: CodexTokenCounters
}

private struct CodexGuardianBridge: Hashable {
    let parent: String
    let turn: String
    let response: String
    let counters: CodexTokenCounters
    let model: String?

    init?(_ observation: CodexUsageObservation) {
        guard let parentID = observation.parentThreadID, !parentID.isEmpty,
            let turnID = observation.rootTurnID, !turnID.isEmpty
        else {
            return nil
        }
        self.parent = parentID
        self.turn = turnID
        self.response = observation.record.identity.responseID
        self.counters = observation.counters
        self.model = observation.record.modelID
    }
}

private struct CodexUsageIndex {
    let threads: Set<String>
    let guardians: Set<CodexGuardianBridge>
    private(set) var bridges: Set<CodexLegacyBridge> = []
    private(set) var ceilings: [String: [Int64]] = [:]
    private(set) var uncertain: Set<String> = []

    init(exact: [CodexUsageObservation], budget: CodexReadBudget) throws {
        self.threads = Set(exact.map(\.record.identity.sessionID))
        self.guardians = Set(exact.compactMap(CodexGuardianBridge.init))
        for item in exact {
            try budget.check()
            let thread = item.record.identity.sessionID
            if let cumulative = item.cumulative {
                self.bridges.insert(
                    CodexLegacyBridge(
                        thread: thread,
                        cumulative: cumulative,
                        last: item.counters
                    )
                )
                let ceiling = cumulative.prefixCeiling(excluding: item.counters)
                if !ceiling.isEmpty {
                    self.ceilings[thread] =
                        self.ceilings[thread].map { zip($0, ceiling).map(min) } ?? ceiling
                } else {
                    self.uncertain.insert(thread)
                }
            }
        }
    }

    func allowsPrefix(_ item: CodexUsageObservation) -> Bool {
        let thread = item.record.identity.sessionID
        guard !self.uncertain.contains(thread), let ceiling = self.ceilings[thread] else {
            return false
        }
        return item.cumulative?.fits(below: ceiling) == true
    }
}

struct CodexUsageResolution {
    let budget: CodexReadBudget

    func resolve(
        _ observations: [CodexUsageObservation],
        issues initialIssues: Set<String>
    ) throws -> CodexReadSnapshot {
        var issues = initialIssues
        let exact = observations.filter { $0.kind == .exact }
        let index = try CodexUsageIndex(exact: exact, budget: self.budget)
        var records = try self.canonicalExact(exact, issues: &issues)
        for item in observations where item.kind != .exact {
            try self.budget.check()
            if item.kind == .legacy {
                let thread = item.record.identity.sessionID
                let bridge = item.cumulative.map { cumulative in
                    CodexLegacyBridge(
                        thread: thread,
                        cumulative: cumulative,
                        last: item.counters
                    )
                }
                if !index.threads.contains(thread) {
                    records.append(item.record)
                } else if let bridge, index.bridges.contains(bridge) {
                    continue
                } else if index.allowsPrefix(item) {
                    records.append(item.record)
                } else {
                    issues.insert("Codex ambiguous mixed counters")
                }
            } else if let bridge = CodexGuardianBridge(item), index.guardians.contains(bridge) {
                continue
            } else {
                issues.insert("Codex ambiguous forwarded usage")
            }
        }
        let canonical = try self.canonicalRecords(records, issues: &issues)
        return CodexReadSnapshot(records: canonical, issues: issues)
    }

    private func canonicalRecords(
        _ records: [LocalUsageRecord],
        issues: inout Set<String>
    ) throws -> [LocalUsageRecord] {
        var unique: [LocalResponseIdentity: LocalUsageRecord] = [:]
        var disputed: Set<LocalResponseIdentity> = []
        for record in records {
            try self.budget.check()
            if let prior = unique[record.identity], prior != record {
                unique.removeValue(forKey: record.identity)
                disputed.insert(record.identity)
                issues.insert("Codex conflicting response copies")
            } else if !disputed.contains(record.identity) {
                unique[record.identity] = record
            }
        }
        return Array(unique.values)
    }

    private func canonicalExact(
        _ observations: [CodexUsageObservation],
        issues: inout Set<String>
    ) throws -> [LocalUsageRecord] {
        let grouped = Dictionary(grouping: observations) { $0.record.identity }
        return try grouped.values.compactMap { copies in
            try self.budget.check()
            let originals = copies.filter(\.isOriginal)
            let owned = originals.isEmpty ? copies : originals
            let plain = owned.filter { !$0.isArchive }
            let candidates = plain.isEmpty ? owned : plain
            guard let first = candidates.first?.record,
                candidates.allSatisfy({ $0.record == first }),
                copies.allSatisfy({ $0.counters == candidates.first?.counters })
            else {
                issues.insert("Codex conflicting response copies")
                return nil
            }
            if originals.isEmpty { issues.insert("Codex response origin unavailable") }
            return first
        }
    }
}
