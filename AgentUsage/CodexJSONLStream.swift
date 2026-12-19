import Foundation
import libzstd

struct CodexJSONLStream {
    let budget: CodexReadBudget

    func read(_ url: URL, compressed: Bool, consume: @escaping (Data) throws -> Void) throws {
        let input = try CodexFileInput(url: url, budget: self.budget)
        _ = try self.parse(input, compressed: compressed, offset: 0) { data, _ in
            try consume(data)
        }
        try input.ensureUnchanged()
    }

    func indexed(_ url: URL, cached: CodexCachedFile?) throws -> CodexIndexedScan {
        let compressed = url.pathExtension == "zst"
        let input = try CodexFileInput(url: url, budget: self.budget)
        let accumulator = CodexUsageCheckpoint(compressed: compressed)
        let previous = cached.flatMap { entry in
            entry.isCompatible(self.budget.limits, compressed: compressed) ? entry : nil
        }
        if let previous, try input.matches(previous, compressed: compressed) {
            try accumulator.restore(previous, budget: self.budget)
            if compressed {
                try input.ensureUnchanged()
                return accumulator.scan(previous)
            }
        } else {
            try input.rewind()
        }
        let offset = accumulator.offset
        let accept: (Data, Bool) -> Void = { data, terminated in
            accumulator.consume(data, terminated: terminated)
        }
        let checkpoint = try self.parse(
            input,
            compressed: compressed,
            offset: offset,
            consume: accept
        )
        try input.ensureUnchanged()
        return accumulator.finish(
            stamp: input.stamp,
            offset: compressed ? Int(input.stamp.size) : checkpoint.offset,
            digest: compressed ? CodexFileInput.digest(input.hasher) : checkpoint.digest,
            limits: self.budget.limits
        )
    }

    private func parse(
        _ input: CodexFileInput,
        compressed: Bool,
        offset: Int,
        consume: @escaping (Data, Bool) throws -> Void
    ) throws -> (offset: Int, digest: String) {
        let lines = CodexStreamLines(budget: self.budget, offset: offset, hasher: input.hasher)
        let accept: (Data) throws -> Void = { data in
            try lines.accept(data, consume: consume)
        }
        if compressed {
            try self.decompress(input, consume: accept)
        } else {
            while let data = try input.nextChunk(maximum: self.budget.limits.chunkBytes) {
                try accept(data)
            }
        }
        try lines.finish(consume: consume)
        return (lines.offset, lines.digest)
    }

    private func decompress(_ inputFile: CodexFileInput, consume: (Data) throws -> Void) throws {
        guard let stream = ZSTD_createDStream() else { throw CodexReadError.damagedArchive }
        defer { ZSTD_freeDStream(stream) }
        try self.check(ZSTD_initDStream(stream))
        try self.check(
            ZSTD_DCtx_setParameter(stream, ZSTD_d_windowLogMax, self.budget.limits.maximumWindowLog)
        )
        var remaining = 1
        var output = [UInt8](repeating: 0, count: self.budget.limits.chunkBytes)
        while let data = try inputFile.nextChunk(maximum: self.budget.limits.chunkBytes) {
            try data.withUnsafeBytes { bytes in
                var input = ZSTD_inBuffer(src: bytes.baseAddress, size: bytes.count, pos: 0)
                repeat {
                    try self.budget.check()
                    let previous = input.pos
                    let produced = try output.withUnsafeMutableBytes { destination in
                        var buffer = ZSTD_outBuffer(
                            dst: destination.baseAddress,
                            size: destination.count,
                            pos: 0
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
