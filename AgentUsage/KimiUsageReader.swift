import Foundation

struct KimiAgentHistory {
    let session: String
    let parent: String?
    let agent: String
    let sessionCreatedAt: Double?
    let wireCreatedAt: Double?
    let events: [KimiUsageEvent]
    let inheritedCount: Int?
    let hasInvalidMarker: Bool
}

actor KimiUsageReader {
    private enum Layout {
        static let sessionVersion = 2
        static let newline: UInt8 = 10
        static let agentDepth = 4
        static let wireDepth = 5
        static let agentsDepth = 3
    }

    private struct Session: Decodable {
        let id: String
        let version: Int
        let createdAt: Double
        let forkedFrom: String?
    }

    func read(from roots: [URL], limits: CodexReadLimits) throws -> LocalStoreReadResult {
        let budget = try CodexReadBudget(limits: limits)
        var histories: [KimiAgentHistory] = []
        var members: [URL: Set<LocalResponseIdentity>] = [:]
        var issues: [URL: Set<String>] = [:]
        var failed: [URL: String] = [:]
        for (index, root) in roots.enumerated() {
            try budget.consumeFile()
            guard members[root] == nil else { continue }
            do {
                let result = try self.collect(root, budget: budget)
                members[root] = try self.identities(result.histories, budget: budget)
                histories.append(contentsOf: result.histories)
                issues[root] = result.issues
            } catch is CancellationError {
                throw CancellationError()
            } catch CodexReadError.limitExceeded {
                throw CodexReadError.limitExceeded
            } catch {
                failed[root] = "Kimi Code store \(index + 1) history unavailable"
            }
        }
        let history = try KimiUsageResolution.resolve(histories, budget: budget, issues: [])
        return try LocalStoreReadResult(
            resolved: history,
            members: members,
            issues: issues,
            failed: failed,
            check: budget.check
        )
    }

    private func identities(
        _ histories: [KimiAgentHistory], budget: CodexReadBudget
    ) throws -> Set<LocalResponseIdentity> {
        var identities: Set<LocalResponseIdentity> = []
        for history in histories {
            for event in history.events {
                try budget.check()
                let identity = try KimiUsageResolution.identity(
                    session: history.session, agent: history.agent, ordinal: event.ordinal
                )
                identities.insert(identity)
            }
        }
        return identities
    }

    private func collect(
        _ root: URL, budget: CodexReadBudget
    ) throws -> (histories: [KimiAgentHistory], issues: Set<String>) {
        var issues: Set<String> = []
        let paths = try self.files(root, budget: budget, issues: &issues)
        var histories: [KimiAgentHistory] = []
        var sessions: [URL: Session] = [:]
        for path in paths.sorted(by: { $0.path < $1.path }) {
            try budget.check()
            let agent = path.deletingLastPathComponent().lastPathComponent
            let directory = path.deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            do {
                let session = try sessions[directory] ?? self.session(directory, budget: budget)
                sessions[directory] = session
                let wire = KimiWireFile(agent: agent)
                let stream = CodexJSONLStream(budget: budget)
                try stream.read(path, compressed: false, consume: wire.consume)
                wire.finish()
                issues.formUnion(wire.issues)
                let history = KimiAgentHistory(
                    session: session.id,
                    parent: session.forkedFrom,
                    agent: agent,
                    sessionCreatedAt: session.createdAt,
                    wireCreatedAt: wire.createdAt,
                    events: wire.events,
                    inheritedCount: wire.inheritedCount,
                    hasInvalidMarker: wire.hasInvalidMarker
                )
                histories.append(history)
            } catch is CancellationError {
                throw CancellationError()
            } catch CodexReadError.limitExceeded {
                throw CodexReadError.limitExceeded
            } catch CodexReadError.fileLimitExceeded {
                issues.insert("Kimi file limit reached")
            } catch CodexReadError.changedSource {
                issues.insert("Kimi history changed during read")
            } catch {
                issues.insert("Kimi unreadable or unsupported session")
            }
        }
        return (histories, issues)
    }

    private func session(_ directory: URL, budget: CodexReadBudget) throws -> Session {
        let path = directory.appendingPathComponent("state.json")
        var data = Data()
        try CodexJSONLStream(budget: budget).read(path, compressed: false) { line in
            guard line.count < budget.limits.maximumRecordBytes - data.count else {
                throw CodexReadError.fileLimitExceeded
            }
            data.append(line)
            data.append(Layout.newline)
        }
        let value = try JSONDecoder().decode(Session.self, from: data)
        guard value.version == Layout.sessionVersion, value.id == directory.lastPathComponent,
            value.createdAt.isFinite, value.createdAt > 0
        else { throw CodexReadError.invalidLocation }
        return value
    }

    private func files(
        _ root: URL, budget: CodexReadBudget, issues: inout Set<String>
    ) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .volumeIsLocalKey]
        let directory = try self.sessionDirectory(root, keys: keys)
        var failed = false
        guard
            let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in
                    failed = true
                    return true
                }
            )
        else { throw CodexReadError.invalidLocation }
        var paths: [URL] = []
        while let path = enumerator.nextObject() as? URL {
            try budget.consumeFile()
            guard let values = try? path.resourceValues(forKeys: keys) else {
                enumerator.skipDescendants()
                issues.insert("Kimi unreadable directory entry")
                continue
            }
            guard values.isSymbolicLink != true, values.volumeIsLocal == true else {
                enumerator.skipDescendants()
                issues.insert("Kimi symbolic or remote history excluded")
                continue
            }
            let depth = enumerator.level
            let isWire = depth == Layout.wireDepth && path.lastPathComponent == "wire.jsonl"
            if values.isDirectory == true {
                let foreignDirectory =
                    depth == Layout.agentsDepth && path.lastPathComponent != "agents"
                if depth > Layout.agentDepth || foreignDirectory {
                    enumerator.skipDescendants()
                }
            } else if isWire {
                paths.append(path)
            } else if path.lastPathComponent == "wire.jsonl" {
                issues.insert("Kimi unsupported session layout")
            }
        }
        guard !failed else { throw CodexReadError.invalidLocation }
        return paths
    }
    private func sessionDirectory(_ root: URL, keys: Set<URLResourceKey>) throws -> URL {
        guard root.isFileURL, root.host == nil || root.host == "localhost" else {
            throw CodexReadError.invalidLocation
        }
        let directory = root.appendingPathComponent("sessions", isDirectory: true)
        for path in [root, directory] {
            let values = try path.resourceValues(forKeys: keys)
            guard values.isDirectory == true, values.isSymbolicLink != true,
                values.volumeIsLocal == true
            else { throw CodexReadError.invalidLocation }
        }
        return directory
    }
}
