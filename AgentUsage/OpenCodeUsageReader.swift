import Foundation

actor OpenCodeUsageReader {
    private struct Collection {
        let current: [OpenCodeEntry]
        let legacy: [OpenCodeEntry]
        let forks: [OpenCodeForkMetadata]
        let currentIDs: Set<LocalResponseIdentity>
        let issues: Set<OpenCodeCoverageIssue>
    }

    private static let identityColumns = 2

    func read(from roots: [URL], limits: OpenCodeReadLimits) throws -> LocalStoreReadResult {
        let budget = try SQLiteReadBudget(limits: limits)
        var current: [OpenCodeEntry] = []
        var legacy: [OpenCodeEntry] = []
        var forks: [OpenCodeForkMetadata] = []
        var currentIDs: Set<LocalResponseIdentity> = []
        var members: [URL: Set<LocalResponseIdentity>] = [:]
        var issues: [URL: Set<String>] = [:]
        var failed: [URL: String] = [:]
        for (index, root) in roots.enumerated() {
            try budget.check()
            guard members[root] == nil else { continue }
            do {
                let result = try self.collect(root, budget: budget)
                current.append(contentsOf: result.current)
                legacy.append(contentsOf: result.legacy)
                forks.append(contentsOf: result.forks)
                currentIDs.formUnion(result.currentIDs)
                let identities = (result.current + result.legacy).compactMap { $0.record?.identity }
                members[root] = Set(identities)
                issues[root] = Set(result.issues.map(\.rawValue))
            } catch LocalStoreError.cancelled {
                throw CancellationError()
            } catch LocalStoreError.deadline {
                throw LocalStoreError.deadline
            } catch LocalStoreError.budgetExceeded {
                throw LocalStoreError.budgetExceeded
            } catch {
                failed[root] = "OpenCode store \(index + 1) history unavailable"
            }
        }
        var mergedIssues: Set<OpenCodeCoverageIssue> = []
        let entries = try OpenCodeForkResolution.merge(
            current: current,
            legacy: legacy,
            currentIDs: currentIDs,
            issues: &mergedIssues,
            checkDeadline: budget.check
        )
        let resolved = try OpenCodeForkResolution(
            entries: entries, forks: forks, maximumDepth: limits.maximumForkDepth
        ).resolve(checkDeadline: budget.check)
        let gaps = Set(mergedIssues.union(resolved.issues).map(\.rawValue))
        let history = LocalHistorySnapshot(records: resolved.records, issues: gaps)
        return try LocalStoreReadResult(
            resolved: history, members: members, issues: issues, failed: failed, check: budget.check
        )
    }

    private func collect(_ url: URL, budget: SQLiteReadBudget) throws -> Collection {
        let database = try ReadOnlySQLite(url: url, budget: budget)
        _ = try database.rows("BEGIN DEFERRED")
        let tables = try self.messageTables(database)
        guard tables.contains("message") || tables.contains("session_message") else {
            throw LocalStoreError.unsupportedSchema
        }
        var issues: Set<OpenCodeCoverageIssue> = []
        let current =
            try tables.contains("session_message")
            ? self.messages(
                database,
                table: "session_message",
                isCurrent: true,
                issues: &issues
            )
            : []
        let legacy =
            try tables.contains("message")
            ? self.messages(
                database,
                table: "message",
                isCurrent: false,
                issues: &issues
            ) : []
        let forks = try tables.contains("session_v2") ? self.forks(database) : []
        let currentIDs =
            try tables.contains("session_message")
            ? self.currentMessageIDs(database, issues: &issues) : []
        _ = try database.rows("COMMIT")
        try budget.check()
        return Collection(
            current: current, legacy: legacy, forks: forks, currentIDs: currentIDs, issues: issues
        )
    }

    private func messageTables(_ database: ReadOnlySQLite) throws -> Set<String> {
        Set(
            try database.rows(
                "SELECT name FROM sqlite_schema WHERE type = 'table' "
                    + "AND name IN ('message', 'session_message', 'session_v2')"
            )
            .compactMap { $0.compactMap(\.self).first }
        )
    }

    private func currentMessageIDs(
        _ database: ReadOnlySQLite, issues: inout Set<OpenCodeCoverageIssue>
    ) throws -> Set<LocalResponseIdentity> {
        let rows = try database.rows("SELECT id, session_id FROM session_message")
        let identities: [LocalResponseIdentity] = try rows.compactMap { row in
            try database.checkDeadline()
            guard row.count == Self.identityColumns, let id = row[0], let session = row[1],
                let identity = try? LocalResponseIdentity(
                    client: .openCode, sessionID: session, responseID: id
                )
            else {
                issues.insert(.invalidRecord)
                return nil
            }
            return identity
        }
        return Set(identities)
    }

    private func columns(_ database: ReadOnlySQLite, table: String) throws -> Set<String> {
        Set(
            try database.rows("SELECT name FROM pragma_table_info('\(table)')")
                .compactMap { row in row.compactMap(\.self).first }
        )
    }

    private func messages(
        _ database: ReadOnlySQLite,
        table: String,
        isCurrent: Bool,
        issues: inout Set<OpenCodeCoverageIssue>
    ) throws -> [OpenCodeEntry] {
        let columns = try self.columns(database, table: table)
        guard Set(["id", "session_id", "data"]).isSubset(of: columns),
            !isCurrent || Set(["seq", "type"]).isSubset(of: columns)
        else {
            throw LocalStoreError.unsupportedSchema
        }
        let query = self.messageQuery(table: table, isCurrent: isCurrent, columns: columns)
        return try database.rows(query).compactMap { row in
            try database.checkDeadline()
            guard let json = row.compactMap(\.self).first else {
                issues.insert(.invalidRecord)
                return nil
            }
            do {
                let metadata = try JSONDecoder().decode(
                    OpenCodeMessageMetadata.self,
                    from: Data(json.utf8)
                )
                guard !metadata.id.isEmpty, !metadata.sessionID.isEmpty else {
                    throw LocalUsageError.missingIdentity
                }
                return try OpenCodeEntry(metadata: metadata, record: metadata.record())
            } catch {
                issues.insert(.invalidRecord)
                return nil
            }
        }
    }

    private func messageQuery(table: String, isCurrent: Bool, columns: Set<String>) -> String {
        let sequence = isCurrent ? "seq" : "NULL"
        let kind = isCurrent ? "type" : "json_extract(data, '$.role')"
        let provider = isCurrent ? "$.model.providerID" : "$.providerID"
        let model = isCurrent ? "$.model.id" : "$.modelID"
        let created =
            columns.contains("time_created")
            ? "COALESCE(json_extract(data, '$.time.created'), time_created)"
            : "json_extract(data, '$.time.created')"
        let integerCounters = ["input", "output", "reasoning", "cache.read", "cache.write"]
            .map { "json_type(data, '$.tokens.\($0)') = 'integer'" }
            .joined(separator: " AND ")
        return """
            SELECT CASE WHEN json_valid(data) THEN CASE
            WHEN json_type(data, '$.tokens') IS NULL OR json_type(data, '$.tokens') = 'null'
            OR (\(integerCounters)) THEN json_object(
                'id', id, 'sessionID', session_id, 'sequence', \(sequence), 'kind', \(kind),
                'created', \(created), 'providerID', json_extract(data, '\(provider)'),
                'modelID', json_extract(data, '\(model)'),
                'summary', json(CASE json_type(data, '$.summary') WHEN 'true' THEN 'true' ELSE 'false' END),
                'parentID', json_extract(data, '$.parentID'),
                'counters', CASE WHEN json_type(data, '$.tokens') IS NOT NULL
                AND json_type(data, '$.tokens') != 'null' THEN json_object(
                    'input', json_extract(data, '$.tokens.input'),
                    'output', json_extract(data, '$.tokens.output'),
                    'reasoning', json_extract(data, '$.tokens.reasoning'),
                    'cacheRead', json_extract(data, '$.tokens.cache.read'),
                    'cacheWrite', json_extract(data, '$.tokens.cache.write')) END
            ) END END FROM \(table)
            """
    }

    private func forks(_ database: ReadOnlySQLite) throws -> [OpenCodeForkMetadata] {
        let columns = try self.columns(database, table: "session_v2")
        guard Set(["id", "fork_session_id", "fork_boundary"]).isSubset(of: columns) else {
            throw LocalStoreError.unsupportedSchema
        }
        let query = """
            SELECT json_object('sessionID', id, 'parentSessionID', fork_session_id,
                'boundaryID', CASE WHEN json_valid(fork_boundary) THEN json_extract(fork_boundary, '$.messageID') END,
                'boundaryType', CASE WHEN json_valid(fork_boundary) THEN json_extract(fork_boundary, '$.type') END)
            FROM session_v2 WHERE fork_session_id IS NOT NULL OR fork_boundary IS NOT NULL
            """
        return try database.rows(query).map { row in
            try database.checkDeadline()
            guard let json = row.compactMap(\.self).first,
                let fork = try? JSONDecoder().decode(
                    OpenCodeForkMetadata.self,
                    from: Data(json.utf8)
                )
            else {
                throw LocalStoreError.unsupportedSchema
            }
            return fork
        }
    }
}
