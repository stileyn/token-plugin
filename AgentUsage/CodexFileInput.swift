import CryptoKit
import Darwin
import Foundation

struct CodexFileStamp: Codable, Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let size: Int64
    let modifiedSeconds: Int
    let modifiedNanos: Int
    let changedSeconds: Int
    let changedNanos: Int

    init(_ info: stat) {
        self.device = info.st_dev
        self.inode = info.st_ino
        self.size = info.st_size
        self.modifiedSeconds = info.st_mtimespec.tv_sec
        self.modifiedNanos = info.st_mtimespec.tv_nsec
        self.changedSeconds = info.st_ctimespec.tv_sec
        self.changedNanos = info.st_ctimespec.tv_nsec
    }

    func sameFile(as other: Self) -> Bool {
        self.device == other.device && self.inode == other.inode
    }
}

final class CodexFileInput {
    let stamp: CodexFileStamp
    private let handle: FileHandle
    private let url: URL
    private let budget: CodexReadBudget
    private var position = 0
    private var charged = 0
    private(set) var hasher = SHA256()

    init(url: URL, budget: CodexReadBudget) throws {
        try budget.check()
        let values = try url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .volumeIsLocalKey,
        ])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
            values.volumeIsLocal == true
        else { throw CodexReadError.invalidLocation }
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else { throw CodexReadError.invalidLocation }
        let opened = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            try? opened.close()
            throw CodexReadError.invalidLocation
        }
        self.handle = opened
        self.stamp = CodexFileStamp(info)
        self.url = url
        self.budget = budget
    }

    static func digest(_ hasher: SHA256) -> String {
        hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func key(_ value: String) -> String {
        self.checksum(Data(value.utf8))
    }

    static func checksum(_ data: Data) -> String {
        var digestState = SHA256()
        digestState.update(data: data)
        return Self.digest(digestState)
    }

    func nextChunk(maximum: Int) throws -> Data? {
        try self.budget.check()
        let size = min(maximum, self.budget.limits.chunkBytes)
        let data = try self.handle.read(upToCount: size) ?? Data()
        self.position += data.count
        let additional = max(0, self.position - self.charged)
        try self.budget.consumeInput(additional)
        self.charged = max(self.charged, self.position)
        self.hasher.update(data: data)
        return data.isEmpty ? nil : data
    }

    func matches(_ cached: CodexCachedFile, compressed: Bool) throws -> Bool {
        guard cached.stamp.sameFile(as: self.stamp), cached.stamp.size <= self.stamp.size,
            !compressed || cached.stamp == self.stamp
        else {
            return false
        }
        return try self.verifyPrefix(bytes: cached.offset, digest: cached.digest)
    }

    func verifyPrefix(bytes: Int, digest: String) throws -> Bool {
        guard bytes >= 0, Int64(bytes) <= self.stamp.size else {
            return false
        }
        while self.position < bytes {
            guard try self.nextChunk(maximum: bytes - self.position) != nil else {
                return false
            }
        }
        return Self.digest(self.hasher) == digest
    }

    func rewind() throws {
        try self.budget.check()
        try self.handle.seek(toOffset: 0)
        self.position = 0
        self.hasher = SHA256()
    }

    func ensureUnchanged() throws {
        var final = stat()
        var path = stat()
        guard fstat(self.handle.fileDescriptor, &final) == 0,
            lstat(self.url.path, &path) == 0,
            CodexFileStamp(final) == self.stamp,
            self.stamp.sameFile(as: CodexFileStamp(path))
        else { throw CodexReadError.changedSource }
    }

    deinit { try? self.handle.close() }
}
