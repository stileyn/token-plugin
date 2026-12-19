import Foundation
import XCTest

final class CodexHistoryBoundaryTests: XCTestCase {
    private func history(_ thread: String) -> Data {
        let counters = """
            {"input_tokens":100,"cached_input_tokens":60,"output_tokens":20,
            "reasoning_output_tokens":5,"total_tokens":120}
            """.replacingOccurrences(of: "\n", with: "")
        let metadata = """
            {"timestamp":"2026-12-19T10:00:00Z","type":"session_meta","payload":{"id":"\(thread)"}}
            """
        let response = """
            {"timestamp":"2026-12-19T10:00:00Z","type":"token_usage_record","payload":{
            "thread_id":"\(thread)","root_turn_id":"turn","response_id":"reply","model":"model",
            "usage":\(counters),"thread_token_usage":\(counters)}}
            """.replacingOccurrences(of: "\n", with: "")
        return Data((metadata + "\n" + response + "\n").utf8)
    }

    func testReplacedFileGetsNoCurrentCreditAcrossNativeBookmarkBoundary() async throws {
        let fixture = try CodexHistoryFixture()
        let replacement = self.history("replacement")
        _ = try fixture.write(self.history("changed"), path: "sessions/changed.jsonl")
        _ = try fixture.write(self.history("stable"), path: "sessions/stable.jsonl")
        let local = CodexUsageReader.nativeVolumeIsLocal
        let store = CodexUsageReader(volumeIsLocal: local) { url, zstd, budget, emit in
            var replaced = false
            try CodexUsageReader.readNativeStream(url, compressed: zstd, budget: budget) { data in
                try emit(data)
                if url.lastPathComponent == "changed.jsonl", !replaced {
                    replaced = true
                    try replacement.write(to: url, options: .atomic)
                }
            }
        }
        let reader = LocalHistoryReader(
            limits: SQLiteUsageFixture.limits,
            codexLimits: .standard,
            readRecords: { urls, _ in
                XCTFail("Codex selection reached OpenCode")
                return try LocalUsageFixtures.storeRead([], roots: urls, issues: [])
            },
            readCodexRecords: { urls, limits in try await store.read(from: urls, limits: limits) }
        )
        let selection = try await reader.prepare(fixture.root, kind: .codex, stores: [])
        let list = try LocalSourceList(stores: [selection], isLegacy: false)
        let result = try await reader.readSources([.codex: list], cached: nil, gaps: [])
        XCTAssertEqual(result.history.records.map(\.identity.sessionID), ["stable"])
        XCTAssertTrue(result.history.issues.contains("Codex history changed during read"))
    }

    func testRemoteDirectoryIsExcludedBeforeDescentAndLimitsStayTyped() async throws {
        let fixture = try CodexHistoryFixture()
        _ = try fixture.write(self.history("remote"), path: "sessions/remote/a.jsonl")
        _ = try fixture.write(self.history("local"), path: "sessions/local.jsonl")
        let reader = CodexUsageReader(
            volumeIsLocal: { url in
                try url.lastPathComponent != "remote" && CodexUsageReader.nativeVolumeIsLocal(url)
            },
            readStream: CodexUsageReader.readNativeStream
        )
        let result = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.map(\.identity.sessionID), ["local"])
        XCTAssertTrue(result.history.issues.contains("Codex remote history excluded"))
        let standard = CodexReadLimits.standard
        let bounded = CodexReadLimits(
            timeout: standard.timeout,
            maximumFiles: 1,
            maximumInputBytes: standard.maximumInputBytes,
            maximumExpandedBytes: standard.maximumExpandedBytes,
            maximumRecordBytes: standard.maximumRecordBytes,
            maximumRecords: standard.maximumRecords,
            chunkBytes: standard.chunkBytes,
            maximumWindowLog: standard.maximumWindowLog
        )
        do {
            _ = try await reader.read(from: [fixture.root], limits: bounded)
            XCTFail("Enumeration exceeded its budget")
        } catch {
            XCTAssertEqual(error as? CodexReadError, .limitExceeded)
        }
    }

    func testOversizedRecordDoesNotEraseStablePeer() async throws {
        let fixture = try CodexHistoryFixture()
        _ = try fixture.write(
            self.history("root"),
            path: "sessions/a.jsonl"
        )
        let length = CodexReadLimits.standard.maximumRecordBytes + 1
        let oversized = String(repeating: "x", count: length)
        _ = try fixture.write(Data(oversized.utf8), path: "sessions/b.jsonl")
        let result = try await CodexUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.map(\.identity.responseID), ["response:reply"])
        XCTAssertTrue(result.history.issues.contains("Codex file limit reached"))
    }

    func testTruncatedFrameCannotCreditEarlierDecompressedRecords() async throws {
        let fixture = try CodexHistoryFixture()
        let good = self.history("root")
        let tail = Data(String(repeating: "{\"type\":\"ignored\"}\n", count: 14_000).utf8)
        let frame = try CodexHistoryFixture.compress(good + tail)
        _ = try fixture.write(Data(frame.dropLast()), path: "archived_sessions/a.jsonl.zst")
        let result = try await CodexUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertTrue(result.history.records.isEmpty)
        XCTAssertTrue(result.history.issues.contains("Codex unreadable or damaged history"))
    }
}
