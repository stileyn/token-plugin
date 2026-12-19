import Darwin
import Foundation
import libzstd

struct CodexJSONLStream {
    private static let newline: UInt8 = 10
    let budget: CodexReadBudget

    func read(_ url: URL, compressed: Bool, consume: @escaping (Data) throws -> Void) throws {
        try self.budget.check()
        let (handle, initial) = try self.open(url)
        defer { try? handle.close() }
        var pending = Data()
        let accept: (Data) throws -> Void = { data in
            try self.budget.consumeOutput(data.count)
            for byte in data {
                if byte == Self.newline {
                    try self.budget.consumeRecord()
                    try consume(pending)
                    pending.removeAll(keepingCapacity: true)
                } else {
                    guard pending.count < self.budget.limits.maximumRecordBytes else {
                        throw CodexReadError.fileLimitExceeded
                    }
                    pending.append(byte)
                }
            }
        }
        if compressed {
            try self.decompress(handle, consume: accept)
        } else {
            while let data = try self.nextChunk(handle) {
                try accept(data)
            }
        }
        if !pending.isEmpty {
            try self.budget.consumeRecord()
            try consume(pending)
        }
        try self.ensureUnchanged(url, handle: handle, initial: initial)
    }

    private func open(_ url: URL) throws -> (FileHandle, stat) {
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
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var initial = stat()
        guard fstat(descriptor, &initial) == 0, initial.st_mode & S_IFMT == S_IFREG else {
            try? handle.close()
            throw CodexReadError.invalidLocation
        }
        return (handle, initial)
    }

    private func ensureUnchanged(_ url: URL, handle: FileHandle, initial: stat) throws {
        var final = stat()
        var path = stat()
        guard fstat(handle.fileDescriptor, &final) == 0, lstat(url.path, &path) == 0,
            initial.st_size == final.st_size,
            initial.st_mtimespec.tv_sec == final.st_mtimespec.tv_sec,
            initial.st_mtimespec.tv_nsec == final.st_mtimespec.tv_nsec,
            path.st_ino == initial.st_ino, path.st_dev == initial.st_dev
        else { throw CodexReadError.changedSource }
    }

    private func nextChunk(_ handle: FileHandle) throws -> Data? {
        try self.budget.check()
        let data = try handle.read(upToCount: self.budget.limits.chunkBytes) ?? Data()
        try self.budget.consumeInput(data.count)
        return data.isEmpty ? nil : data
    }

    private func decompress(_ handle: FileHandle, consume: (Data) throws -> Void) throws {
        guard let stream = ZSTD_createDStream() else { throw CodexReadError.damagedArchive }
        defer { ZSTD_freeDStream(stream) }
        try self.check(ZSTD_initDStream(stream))
        try self.check(
            ZSTD_DCtx_setParameter(stream, ZSTD_d_windowLogMax, self.budget.limits.maximumWindowLog)
        )
        var remaining = 1
        var output = [UInt8](repeating: 0, count: self.budget.limits.chunkBytes)
        while let data = try self.nextChunk(handle) {
            try data.withUnsafeBytes { bytes in
                var input = ZSTD_inBuffer(src: bytes.baseAddress, size: bytes.count, pos: 0)
                repeat {
                    try self.budget.check()
                    let previous = input.pos
                    let produced = try output.withUnsafeMutableBytes { destination in
                        var buffer = ZSTD_outBuffer(
                            dst: destination.baseAddress, size: destination.count, pos: 0
                        )
                        remaining = ZSTD_decompressStream(stream, &buffer, &input)
                        try self.check(remaining)
                        return buffer.pos
                    }
                    if produced == 0, input.pos == input.size { break }
                    guard produced > 0 || input.pos > previous else {
                        throw CodexReadError.damagedArchive
                    }
                    try consume(Data(output.prefix(produced)))
                    if input.pos == input.size, produced < output.count { break }
                } while input.pos < input.size || remaining != 0
            }
        }
        guard remaining == 0 else { throw CodexReadError.damagedArchive }
    }

    private func check(_ result: Int) throws {
        if ZSTD_getErrorCode(result) == ZSTD_error_frameParameter_windowTooLarge {
            throw CodexReadError.fileLimitExceeded
        }
        guard ZSTD_isError(result) == 0 else { throw CodexReadError.damagedArchive }
    }
}
