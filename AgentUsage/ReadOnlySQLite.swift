import Foundation
import SQLite3

struct OpenCodeReadLimits: Sendable {
    let timeout: Duration
    let maximumRows: Int
    let maximumBytes: Int32
    let progressInstructions: Int32
    let maximumForkDepth: Int
}

enum LocalStoreError: Error, Equatable {
    case invalidLimits
    case invalidLocation
    case openFailed
    case busy
    case corrupt
    case deadline
    case cancelled
    case budgetExceeded
    case unsupportedSchema
    case readFailed
    case writeRejected
}

private final class SQLiteReadDeadline {
    let end: ContinuousClock.Instant

    var expired: Bool {
        ContinuousClock.now >= self.end
    }

    init(timeout: Duration) {
        self.end = ContinuousClock.now.advanced(by: timeout)
    }
}

final class ReadOnlySQLite {
    private var handle: OpaquePointer?
    private let deadline: SQLiteReadDeadline
    private let limits: OpenCodeReadLimits
    private var rowsRead = 0
    private var bytesRead = 0

    init(url: URL, limits: OpenCodeReadLimits) throws {
        guard limits.timeout > .zero, limits.timeout <= .milliseconds(Int32.max),
            limits.maximumRows > 0, limits.maximumBytes > 0,
            limits.progressInstructions > 0, limits.maximumForkDepth > 0
        else {
            throw LocalStoreError.invalidLimits
        }
        guard url.isFileURL, url.host == nil || url.host == "localhost" else {
            throw LocalStoreError.invalidLocation
        }
        self.limits = limits
        self.deadline = SQLiteReadDeadline(timeout: limits.timeout)
        var connection: OpaquePointer?
        let result = sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READONLY, nil)
        guard result == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw LocalStoreError.openFailed
        }
        self.handle = connection
        guard sqlite3_db_readonly(connection, "main") == 1 else {
            sqlite3_close(connection)
            self.handle = nil
            throw LocalStoreError.writeRejected
        }
        sqlite3_limit(connection, SQLITE_LIMIT_LENGTH, limits.maximumBytes)
        sqlite3_progress_handler(
            connection,
            limits.progressInstructions,
            { context in
                guard let context else {
                    return 1
                }
                let readDeadline = Unmanaged<SQLiteReadDeadline>.fromOpaque(context)
                    .takeUnretainedValue()
                return readDeadline.expired || Task<Never, Never>.isCancelled ? 1 : 0
            },
            Unmanaged.passUnretained(self.deadline).toOpaque()
        )
    }

    func rows(_ sql: String) throws -> [[String?]] {
        try self.checkDeadline()
        let remaining = ContinuousClock.now.duration(to: self.deadline.end) / .milliseconds(1)
        let milliseconds = Int32(min(max(remaining, 0), Double(Int32.max)))
        sqlite3_busy_timeout(self.handle, milliseconds)
        var statement: OpaquePointer?
        let result = sqlite3_prepare_v2(self.handle, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard result == SQLITE_OK, let statement else {
            throw self.error(for: result)
        }
        guard sqlite3_stmt_readonly(statement) != 0 else {
            throw LocalStoreError.writeRejected
        }
        var rows: [[String?]] = []
        while true {
            try self.checkDeadline()
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE {
                return rows
            }
            guard status == SQLITE_ROW else {
                throw self.error(for: status)
            }
            self.rowsRead += 1
            guard self.rowsRead <= self.limits.maximumRows else {
                throw LocalStoreError.budgetExceeded
            }
            var row: [String?] = []
            for index in 0..<sqlite3_column_count(statement) {
                let bytes = Int(sqlite3_column_bytes(statement, index))
                guard bytes <= Int(self.limits.maximumBytes) - self.bytesRead else {
                    throw LocalStoreError.budgetExceeded
                }
                self.bytesRead += bytes
                if let text = sqlite3_column_text(statement, index) {
                    let buffer = UnsafeBufferPointer(start: text, count: bytes)
                    guard let value = String(bytes: buffer, encoding: .utf8) else {
                        throw LocalStoreError.readFailed
                    }
                    row.append(value)
                } else {
                    row.append(nil)
                }
            }
            rows.append(row)
        }
    }

    func checkDeadline() throws {
        if Task<Never, Never>.isCancelled {
            throw LocalStoreError.cancelled
        }
        if self.deadline.expired {
            throw LocalStoreError.deadline
        }
    }

    private func error(for code: Int32) -> LocalStoreError {
        if Task<Never, Never>.isCancelled {
            return .cancelled
        }
        switch code {
        case SQLITE_BUSY, SQLITE_LOCKED:
            return .busy

        case SQLITE_CORRUPT, SQLITE_NOTADB:
            return .corrupt

        case SQLITE_INTERRUPT:
            return .deadline

        case SQLITE_TOOBIG:
            return .budgetExceeded

        default:
            return .readFailed
        }
    }

    deinit {
        sqlite3_progress_handler(self.handle, 0, nil, nil)
        sqlite3_close(self.handle)
    }
}
