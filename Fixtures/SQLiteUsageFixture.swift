#if DEBUG
    import Foundation
    import SQLite3

    struct SQLiteMessageFixture {
        let id: String
        let session: String
        let sequence: Int
        let kind: String
        let data: String
        let current: Bool
    }

    final class SQLiteUsageFixture {
        static let limits = OpenCodeReadLimits(
            timeout: .seconds(2),
            maximumRows: 10_000,
            maximumBytes: 2_000_000,
            progressInstructions: 100,
            maximumForkDepth: 32
        )

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        let url: URL
        private var writer: OpaquePointer?

        init() throws {
            try FileManager.default.createDirectory(
                at: self.directory, withIntermediateDirectories: true
            )
            self.url = self.directory.appendingPathComponent("synthetic.sqlite")
            let status = sqlite3_open(self.url.path, &self.writer)
            guard status == SQLITE_OK else {
                throw LocalStoreError.openFailed
            }
        }

        static func payload(current: Bool) -> String {
            self.payload(current: current, input: "30", extra: "")
        }

        static func payload(current: Bool, input: String, extra: String) -> String {
            let identity =
                current
                ? "\"model\":{\"id\":\"model-a\",\"providerID\":\"commandcode\"}"
                : "\"role\":\"assistant\",\"providerID\":\"commandcode\",\"modelID\":\"model-a\""
            return "{\(identity),\"tokens\":{\"input\":\(input),\"output\":15,\"reasoning\":5,"
                + "\"cache\":{\"read\":60,\"write\":10}}\(extra)}"
        }

        func execute(_ sql: String) throws {
            guard sqlite3_exec(self.writer, sql, nil, nil, nil) == SQLITE_OK else {
                throw LocalStoreError.readFailed
            }
        }

        func schema(legacy: Bool, current: Bool) throws {
            if legacy {
                try self.execute(
                    "CREATE TABLE message(id TEXT PRIMARY KEY, session_id TEXT, time_created INTEGER, data TEXT)"
                )
                try self.execute(
                    "CREATE TABLE session(id TEXT PRIMARY KEY, parent_id TEXT, tokens INTEGER)"
                )
            }
            if current {
                try self.execute(
                    "CREATE TABLE session_message(id TEXT PRIMARY KEY, session_id TEXT, type TEXT, "
                        + "seq INTEGER, time_created INTEGER, data TEXT)"
                )
                try self.execute(
                    "CREATE TABLE session_v2(id TEXT PRIMARY KEY, parent_id TEXT, fork_session_id TEXT, "
                        + "fork_boundary TEXT, tokens_input INTEGER)"
                )
            }
        }

        func message(_ message: SQLiteMessageFixture) throws {
            let table = message.current ? "session_message" : "message"
            let columns =
                message.current
                ? "id, session_id, type, seq, time_created, data"
                : "id, session_id, time_created, data"
            let created = 1_797_415_200_000
            let escaped = message.data.replacingOccurrences(of: "'", with: "''")
            let prefix = "'\(message.id)', '\(message.session)', "
            let typed = message.current ? "'\(message.kind)', \(message.sequence), " : ""
            try self.execute(
                "INSERT INTO \(table)(\(columns)) VALUES(\(prefix)\(typed)\(created), '\(escaped)')"
            )
        }

        func assistant(id: String, session: String, sequence: Int) throws {
            try self.message(
                SQLiteMessageFixture(
                    id: id,
                    session: session,
                    sequence: sequence,
                    kind: "assistant",
                    data: Self.payload(current: true),
                    current: true
                )
            )
        }

        func user(id: String, session: String, sequence: Int) throws {
            try self.message(
                SQLiteMessageFixture(
                    id: id,
                    session: session,
                    sequence: sequence,
                    kind: "user",
                    data: "{}",
                    current: true
                )
            )
        }

        func fork(session: String, parent: String, boundary: String, type: String) throws {
            let json = "{\"type\":\"\(type)\",\"messageID\":\"\(boundary)\"}"
            try self.execute(
                "INSERT INTO session_v2(id, fork_session_id, fork_boundary) "
                    + "VALUES('\(session)', '\(parent)', '\(json)')"
            )
        }

        deinit {
            sqlite3_close(self.writer)
            try? FileManager.default.removeItem(at: self.directory)
        }
    }
#endif
