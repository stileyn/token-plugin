enum CodexReadError: Error, Equatable {
    case invalidLocation
    case limitExceeded
    case fileLimitExceeded
    case damagedArchive
    case changedSource
}

final class CodexReadBudget {
    let limits: CodexReadLimits
    private let deadline: ContinuousClock.Instant
    private var inputBytes = 0
    private var expandedBytes = 0
    private var records = 0
    private var files = 0
    private var cacheBytes = 0

    init(limits: CodexReadLimits) throws {
        guard limits.timeout > .zero,
            limits.maximumFiles > 0,
            limits.maximumInputBytes > 0,
            limits.maximumExpandedBytes > 0,
            limits.maximumRecordBytes > 0,
            limits.maximumRecords > 0,
            limits.chunkBytes > 0,
            limits.chunkBytes <= limits.maximumRecordBytes
        else { throw CodexReadError.limitExceeded }
        self.limits = limits
        self.deadline = ContinuousClock.now.advanced(by: limits.timeout)
    }

    func check() throws {
        try Task.checkCancellation()
        guard ContinuousClock.now < self.deadline else { throw CodexReadError.limitExceeded }
    }

    func consumeInput(_ count: Int) throws {
        try self.check()
        guard count <= self.limits.maximumInputBytes - self.inputBytes else {
            throw CodexReadError.limitExceeded
        }
        self.inputBytes += count
    }

    func consumeOutput(_ count: Int) throws {
        try self.check()
        guard count <= self.limits.maximumExpandedBytes - self.expandedBytes else {
            throw CodexReadError.limitExceeded
        }
        self.expandedBytes += count
    }

    func consumeRecord() throws {
        try self.check()
        guard self.records < self.limits.maximumRecords else {
            throw CodexReadError.limitExceeded
        }
        self.records += 1
    }

    func consumeCache(_ count: Int) throws {
        try self.check()
        guard count >= 0, count <= self.limits.maximumExpandedBytes - self.cacheBytes else {
            throw CodexReadError.limitExceeded
        }
        self.cacheBytes += count
    }

    func consumeFile() throws {
        try self.check()
        guard self.files < self.limits.maximumFiles else { throw CodexReadError.limitExceeded }
        self.files += 1
    }
}

struct CodexReadLimits: Sendable {
    private enum Defaults {
        static let timeoutSeconds = 5
        static let fileCount = 10_000
        static let inputBytes = 33_554_432
        static let expandedBytes = 134_217_728
        static let recordBytes = 1_048_576
        static let recordCount = 250_000
        static let chunkBytes = 65_536
        static let windowLog = 23
    }

    static let standard = Self(
        timeout: .seconds(Defaults.timeoutSeconds),
        maximumFiles: Defaults.fileCount,
        maximumInputBytes: Defaults.inputBytes,
        maximumExpandedBytes: Defaults.expandedBytes,
        maximumRecordBytes: Defaults.recordBytes,
        maximumRecords: Defaults.recordCount,
        chunkBytes: Defaults.chunkBytes,
        maximumWindowLog: Int32(Defaults.windowLog)
    )

    let timeout: Duration
    let maximumFiles: Int
    let maximumInputBytes: Int
    let maximumExpandedBytes: Int
    let maximumRecordBytes: Int
    let maximumRecords: Int
    let chunkBytes: Int
    let maximumWindowLog: Int32
}
