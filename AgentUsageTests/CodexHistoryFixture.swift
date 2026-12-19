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

    static func responses(_ session: String, replies: [String], input: Int) -> Data {
        let metadata = """
            {"type":"session_meta","payload":{"id":"\(session)","model_provider":"openai"}}
            """
        let output = 20
        let counters = """
            {"input_tokens":\(input),"cached_input_tokens":60,"output_tokens":20,
            "reasoning_output_tokens":5,"total_tokens":\(input + output)}
            """.replacingOccurrences(of: "\n", with: "")
        let lines = replies.map { response in
            """
            {"timestamp":"2026-12-19T10:00:00Z","type":"token_usage_record",
            "payload":{"thread_id":"\(session)","response_id":"\(response)","model":"model-a",
            "root_turn_id":"turn","usage":\(counters),"thread_token_usage":\(counters)}}
            """.replacingOccurrences(of: "\n", with: "")
        }
        return Data(([metadata] + lines).joined(separator: "\n").appending("\n").utf8)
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
