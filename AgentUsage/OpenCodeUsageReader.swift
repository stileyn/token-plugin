import Foundation

actor OpenCodeUsageReader {
    func read(
        from url: URL,
        limits: OpenCodeReadLimits
    ) throws -> OpenCodeReadSnapshot {
        let database = try ReadOnlySQLite(
            url: url,
            budget: SQLiteReadBudget(limits: limits)
        )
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
            try tables.contains("session_message") ? self.currentMessageIDs(database) : []
        let entries = try self.merge(
            current: current,
            legacy: legacy,
            currentIDs: currentIDs,
            issues: &issues,
            checkDeadline: database.checkDeadline
        )
        let resolved = try OpenCodeForkResolution(
            entries: entries, forks: forks, maximumDepth: limits.maximumForkDepth
        ).resolve(checkDeadline: database.checkDeadline)
        _ = try database.rows("COMMIT")
        return OpenCodeReadSnapshot(
            records: resolved.records,
            issues: issues.union(resolved.issues)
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

    private func currentMessageIDs(_ database: ReadOnlySQLite) throws -> Set<String> {
        let rows = try database.rows("SELECT id FROM session_message")
        return Set(rows.compactMap { $0.compactMap(\.self).first })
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

    private func merge(
        current: [OpenCodeEntry],
        legacy: [OpenCodeEntry],
        currentIDs: Set<String>,
        issues: inout Set<OpenCodeCoverageIssue>,
        checkDeadline: () throws -> Void
    ) throws -> [OpenCodeEntry] {
        var entries = current
        var consumed: Set<String> = []
        for (index, entry) in entries.enumerated() where entry.metadata.kind == "compaction" {
            try checkDeadline()
            let matching = legacy.filter { candidate in
                candidate.metadata.summary == true
                    && candidate.metadata.parentID == entry.metadata.id
                    && candidate.metadata.sessionID == entry.metadata.sessionID
            }
            guard !matching.isEmpty else {
                continue
            }
            if matching.count == 1, let candidate = matching.first, let record = candidate.record {
                consumed.insert(candidate.metadata.id)
                if let currentRecord = entry.record, currentRecord.tokens != record.tokens {
                    issues.insert(.conflictingMigration)
                    entries[index].record = nil
                } else if entry.record == nil {
                    entries[index].record = record
                }
            } else {
                issues.insert(.conflictingMigration)
                consumed.formUnion(matching.map(\.metadata.id))
            }
        }
        entries.append(
            contentsOf: legacy.filter { entry in
                !currentIDs.contains(entry.metadata.id) && !consumed.contains(entry.metadata.id)
            }
        )
        return entries
    }
}
