import Foundation

enum KimiUsageResolution {
    private struct Key: Hashable {
        let session: String
        let agent: String
    }

    private static let millisecondsPerSecond = 1_000.0

    static func identity(
        session: String, agent: String, ordinal: Int
    ) throws -> LocalResponseIdentity {
        try LocalResponseIdentity(
            client: .kimiCode,
            sessionID: session,
            responseID: "agent:\(agent.utf8.count):\(agent):usage:\(ordinal)"
        )
    }

    static func resolve(
        _ histories: [KimiAgentHistory], budget: CodexReadBudget, issues: Set<String>
    ) throws -> LocalHistorySnapshot {
        var gaps = issues
        let grouped = Dictionary(grouping: histories) { Key(session: $0.session, agent: $0.agent) }
        var records: [LocalUsageRecord] = []
        for (key, copies) in grouped {
            try budget.check()
            guard Set(copies.map(\.parent)).count == 1 else {
                gaps.insert("Kimi conflicting session provenance excluded")
                continue
            }
            var candidates: [Int: [KimiUsageEvent]] = [:]
            for history in copies {
                let prefix = try self.prefix(history, grouped: grouped, budget: budget, gaps: &gaps)
                for event in history.events where event.ordinal > prefix {
                    candidates[event.ordinal, default: []].append(event)
                }
            }
            for (ordinal, events) in candidates {
                try budget.check()
                guard let event = events.first, events.allSatisfy({ $0 == event }) else {
                    gaps.insert("Kimi conflicting usage copies excluded")
                    continue
                }
                let identity = try self.identity(
                    session: key.session, agent: key.agent, ordinal: ordinal
                )
                let record = LocalUsageRecord(
                    identity: identity,
                    timestamp: Date(timeIntervalSince1970: event.time / Self.millisecondsPerSecond),
                    kind: .assistant,
                    providerID: nil,
                    modelID: event.model,
                    tokens: event.tokens
                )
                records.append(record)
            }
        }
        return LocalHistorySnapshot(records: records, issues: gaps)
    }

    private static func prefix(
        _ history: KimiAgentHistory,
        grouped: [Key: [KimiAgentHistory]],
        budget: CodexReadBudget,
        gaps: inout Set<String>
    ) throws -> Int {
        if try self.hasCycle(history, grouped: grouped, budget: budget) {
            gaps.insert("Kimi cyclic fork provenance")
        }
        if history.hasInvalidMarker {
            return Int.max
        }
        guard let inherited = history.inheritedCount else {
            if history.parent != nil {
                guard let created = history.wireCreatedAt, let forked = history.sessionCreatedAt,
                    created > forked
                else {
                    gaps.insert("Kimi ambiguous inherited usage excluded")
                    return Int.max
                }
                return 0
            }
            return 0
        }
        let prefix = history.events.filter { $0.ordinal <= inherited }
        guard !prefix.isEmpty else {
            return inherited
        }
        guard let parent = history.parent,
            let originals = grouped[Key(session: parent, agent: history.agent)],
            try originals.contains(where: { original in
                try self.matches(prefix, in: original.events, budget: budget)
            })
        else {
            gaps.insert("Kimi ambiguous inherited usage excluded")
            return inherited
        }
        return inherited
    }

    private static func hasCycle(
        _ history: KimiAgentHistory, grouped: [Key: [KimiAgentHistory]], budget: CodexReadBudget
    ) throws -> Bool {
        var visited: Set<Key> = []
        var current: KimiAgentHistory? = history
        while let entry = current {
            try budget.check()
            let key = Key(session: entry.session, agent: entry.agent)
            guard visited.insert(key).inserted else {
                return true
            }
            current = entry.parent.flatMap { grouped[Key(session: $0, agent: entry.agent)]?.first }
        }
        return false
    }

    private static func matches(
        _ copied: [KimiUsageEvent], in original: [KimiUsageEvent], budget: CodexReadBudget
    ) throws -> Bool {
        var remaining = original[...]
        for event in copied {
            let index = try remaining.firstIndex { candidate in
                try budget.check()
                return candidate.matches(event)
            }
            guard let index else {
                return false
            }
            remaining = remaining.suffix(from: remaining.index(after: index))
        }
        return true
    }
}
