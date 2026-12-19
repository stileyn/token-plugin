import Foundation
import SQLite3

final class CodexIndexDatabase {
    private var handle: OpaquePointer?
    private let budget: CodexReadBudget

    init(url: URL, budget: CodexReadBudget) throws {
        self.budget = budget
        try budget.check()
        let location = try Self.location(url)
        guard
            sqlite3_open_v2(
                location,
                &self.handle,
                SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW,
                nil
            ) == SQLITE_OK
        else { throw LocalStoreError.openFailed }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        if attributes[.posixPermissions] as? Int != 0o600 {
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: url.path
            )
        }
        sqlite3_limit(
            self.handle,
            SQLITE_LIMIT_LENGTH,
            Int32(clamping: budget.limits.maximumExpandedBytes)
        )
        sqlite3_progress_handler(
            self.handle,
            LocalHistoryReader.standardLimits.progressInstructions,
            { context in
                guard let context else {
                    return 1
                }
                let activeBudget = Unmanaged<CodexReadBudget>.fromOpaque(context)
                    .takeUnretainedValue()
                return (try? activeBudget.check()) == nil ? 1 : 0
            },
            Unmanaged.passUnretained(budget).toOpaque()
        )
        try self.configure()
    }

    private static func location(_ url: URL) throws -> String {
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: parent,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        guard parent.resolvingSymlinksInPath() == parent.standardizedFileURL else {
            throw CodexReadError.invalidLocation
        }
        if FileManager.default.fileExists(atPath: url.path) {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw CodexReadError.invalidLocation
            }
        }
        guard let physical = realpath(parent.path, nil) else {
            throw CodexReadError.invalidLocation
        }
        defer { free(physical) }
        return String(cString: physical) + "/" + url.lastPathComponent
    }

    static func discard(_ url: URL) {
        let parent = url.deletingLastPathComponent()
        guard parent.resolvingSymlinksInPath() == parent.standardizedFileURL else {
            return
        }
        for path in [url, URL(fileURLWithPath: url.path + "-journal")] {
            guard
                let values = try? path.resourceValues(forKeys: [
                    .isRegularFileKey, .isSymbolicLinkKey,
                ]),
                values.isRegularFile == true, values.isSymbolicLink != true
            else { continue }
            try? FileManager.default.removeItem(at: path)
        }
    }

    private func configure() throws {
        try self.execute("PRAGMA secure_delete = ON", values: [])
        try self.execute("PRAGMA journal_mode = DELETE", values: [])
        let version = try self.scalar("PRAGMA user_version")
        if version != CodexCachedFile.parserVersion {
            try self.execute("DROP TABLE IF EXISTS files", values: [])
            try self.execute(
                """
                CREATE TABLE files (
                store BLOB NOT NULL, scope BLOB NOT NULL, name BLOB NOT NULL,
                payload BLOB NOT NULL, checksum BLOB NOT NULL,
                PRIMARY KEY(scope, name)) WITHOUT ROWID
                """,
                values: []
            )
            try self.execute("PRAGMA user_version = \(CodexCachedFile.parserVersion)", values: [])
        }
        try self.execute(
            "SELECT store, scope, name, payload, checksum FROM files LIMIT 0",
            values: []
        )
    }

    func payload(scope: String, name: String) throws -> Data? {
        let statement = try self.prepare(
            "SELECT payload, checksum FROM files WHERE scope = ? AND name = ?",
            values: [Data(scope.utf8), Data(name.utf8)]
        )
        defer { sqlite3_finalize(statement) }
        let status = sqlite3_step(statement)
        if status == SQLITE_DONE {
            return nil
        }
        guard status == SQLITE_ROW else { throw LocalStoreError.readFailed }
        let count = Int(sqlite3_column_bytes(statement, 0))
        try self.budget.consumeCache(count)
        guard let bytes = sqlite3_column_blob(statement, 0) else {
            throw LocalStoreError.corrupt
        }
        let payload = Data(bytes: bytes, count: count)
        let checksumCount = Int(sqlite3_column_bytes(statement, 1))
        try self.budget.consumeCache(checksumCount)
        guard let checksum = sqlite3_column_blob(statement, 1),
            Data(bytes: checksum, count: checksumCount)
                == Data(CodexFileInput.checksum(payload).utf8)
        else { throw LocalStoreError.corrupt }
        return payload
    }

    func execute(_ sql: String, values: [Data]) throws {
        let statement = try self.prepare(sql, values: values)
        defer { sqlite3_finalize(statement) }
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            try self.budget.check()
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else {
            throw NSError(domain: "CodexIndexSQLite", code: Int(status))
        }
    }

    private func scalar(_ sql: String) throws -> Int {
        let statement = try self.prepare(sql, values: [])
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw LocalStoreError.corrupt }
        return Int(sqlite3_column_int(statement, 0))
    }

    private func prepare(_ sql: String, values: [Data]) throws -> OpaquePointer {
        try self.budget.check()
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(self.handle, sql, -1, &statement, nil) == SQLITE_OK,
            let statement
        else { throw LocalStoreError.corrupt }
        do {
            for (index, data) in values.enumerated() {
                let status = data.withUnsafeBytes { bytes in
                    sqlite3_bind_blob(
                        statement,
                        Int32(index + 1),
                        bytes.baseAddress,
                        Int32(clamping: bytes.count),
                        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                    )
                }
                guard status == SQLITE_OK else { throw LocalStoreError.writeRejected }
            }
            return statement
        } catch {
            sqlite3_finalize(statement)
            throw error
        }
    }

    deinit {
        sqlite3_progress_handler(self.handle, 0, nil, nil)
        sqlite3_close(self.handle)
    }
}
