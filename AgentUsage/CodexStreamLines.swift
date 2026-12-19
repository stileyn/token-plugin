import CryptoKit
import Foundation

final class CodexStreamLines {
    private static let newline: UInt8 = 10
    private let budget: CodexReadBudget
    private var pending = Data()
    private var position: Int
    private var hasher: SHA256
    private(set) var offset: Int
    private(set) var digest: String

    init(budget: CodexReadBudget, offset: Int, hasher: SHA256) {
        self.budget = budget
        self.position = offset
        self.offset = offset
        self.hasher = hasher
        self.digest = CodexFileInput.digest(hasher)
    }

    func accept(_ data: Data, consume: (Data, Bool) throws -> Void) throws {
        try self.budget.consumeOutput(data.count)
        if let end = data.lastIndex(of: Self.newline) {
            let count = data.distance(from: data.startIndex, to: end) + 1
            self.hasher.update(data: data.prefix(count))
            self.offset = self.position + count
            self.digest = CodexFileInput.digest(self.hasher)
            self.hasher.update(data: data.dropFirst(count))
        } else {
            self.hasher.update(data: data)
        }
        self.position += data.count
        for byte in data {
            if byte == Self.newline {
                try self.budget.consumeRecord()
                try consume(self.pending, true)
                self.pending.removeAll(keepingCapacity: true)
            } else {
                guard self.pending.count < self.budget.limits.maximumRecordBytes else {
                    throw CodexReadError.fileLimitExceeded
                }
                self.pending.append(byte)
            }
        }
    }

    func finish(consume: (Data, Bool) throws -> Void) throws {
        if !self.pending.isEmpty {
            try self.budget.consumeRecord()
            try consume(self.pending, false)
        }
    }
}
