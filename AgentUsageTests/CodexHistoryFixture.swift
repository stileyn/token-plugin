import Foundation
import libzstd

final class CodexHistoryFixture {
    let root: URL

    init() throws {
        self.root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
    }

    static func compress(_ data: Data) throws -> Data {
        var result = [UInt8](repeating: 0, count: ZSTD_compressBound(data.count))
        let size = data.withUnsafeBytes { source in
            result.withUnsafeMutableBytes { destination in
                ZSTD_compress(
                    destination.baseAddress, destination.count, source.baseAddress, source.count, 1
                )
            }
        }
        guard ZSTD_isError(size) == 0 else { throw CodexReadError.damagedArchive }
        return Data(result.prefix(size))
    }

    func write(_ data: Data, path: String) throws -> URL {
        try self.write(data, path: path, compressed: false)
    }

    func write(_ data: Data, path: String, compressed: Bool) throws -> URL {
        let url = self.root.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try (compressed ? Self.compress(data) : data).write(to: url)
        return url
    }

    deinit {
        try? FileManager.default.removeItem(at: self.root)
    }
}
