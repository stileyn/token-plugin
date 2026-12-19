import Foundation
import XCTest

final class CodexMultiStoreTests: XCTestCase {
    func testNativeReaderCombinesDirectAndOrcaCopiesBeforeResolution() async throws {
        let direct = try CodexHistoryFixture()
        let managed = try CodexHistoryFixture()
        _ = try direct.write(
            CodexHistoryFixture.responses("root", replies: ["a", "b"], input: 100),
            path: "sessions/direct.jsonl"
        )
        let copy = try managed.write(
            CodexHistoryFixture.responses("root", replies: ["a", "b"], input: 100),
            path: "sessions/copy.jsonl"
        )
        let reader = CodexUsageReader()
        let copied = try await reader.read(from: [direct.root, managed.root], limits: .standard)
        XCTAssertEqual(copied.history.records.count, 2)
        XCTAssertTrue(copied.history.issues.isEmpty)
        try CodexHistoryFixture.responses("root", replies: ["a", "b", "c"], input: 100)
            .write(to: copy)
        let extended = try await reader.read(from: [direct.root, managed.root], limits: .standard)
        XCTAssertEqual(extended.history.records.count, 3)
        XCTAssertEqual(extended.history.records.reduce(0) { $0 + $1.tokens.total }, 360)
        XCTAssertEqual(extended.stores[direct.root]?.records.count, 2)
        XCTAssertEqual(extended.stores[managed.root]?.records.count, 3)
        XCTAssertTrue(extended.failed.isEmpty)
        _ = try managed.write(
            CodexHistoryFixture.responses("independent", replies: ["a"], input: 100),
            path: "sessions/independent.jsonl"
        )
        let separate = try await reader.read(from: [direct.root, managed.root], limits: .standard)
        XCTAssertEqual(separate.history.records.count, 4)
        let sessions = Set(separate.history.records.map(\.identity.sessionID))
        XCTAssertEqual(sessions, ["root", "independent"])
    }

    func testFailedRootIsNamedWithoutDroppingVerifiedPeer() async throws {
        let direct = try CodexHistoryFixture()
        _ = try direct.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/direct.jsonl"
        )
        let missing = direct.root.appendingPathComponent("missing")
        let reader = CodexUsageReader()
        let result = try await reader.read(from: [missing, direct.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 1)
        XCTAssertEqual(result.failed[missing], "Codex store 1 history unavailable")
        XCTAssertNil(result.stores[missing])
        XCTAssertTrue(try XCTUnwrap(result.stores[direct.root]).issues.isEmpty)
        XCTAssertFalse(result.history.issues.isEmpty)
    }

    func testSharedBudgetCannotPublishAnUnresolvedPrefix() async throws {
        let direct = try CodexHistoryFixture()
        let managed = try CodexHistoryFixture()
        for (root, session) in [(direct, "root"), (managed, "independent")] {
            _ = try root.write(
                CodexHistoryFixture.responses(session, replies: ["a"], input: 100),
                path: "sessions/a.jsonl"
            )
        }
        let base = CodexReadLimits.standard
        let limits = CodexReadLimits(
            timeout: base.timeout,
            maximumFiles: base.maximumFiles,
            maximumInputBytes: base.maximumInputBytes,
            maximumExpandedBytes: base.maximumExpandedBytes,
            maximumRecordBytes: base.maximumRecordBytes,
            maximumRecords: 3,
            chunkBytes: base.chunkBytes,
            maximumWindowLog: base.maximumWindowLog
        )
        do {
            let reader = CodexUsageReader()
            _ = try await reader.read(from: [direct.root, managed.root], limits: limits)
            XCTFail("Expected aggregate record limit")
        } catch { XCTAssertEqual(error as? CodexReadError, .limitExceeded) }
    }

    func testExactAndLegacyTwinsInDifferentRootsResolveOnce() async throws {
        let direct = try CodexHistoryFixture()
        let legacy = try CodexHistoryFixture()
        _ = try direct.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/direct.jsonl"
        )
        var data = CodexHistoryFixture.responses("root", replies: [], input: 100)
        let counters = """
            {"input_tokens":100,"cached_input_tokens":60,"output_tokens":20,
            "reasoning_output_tokens":5,"total_tokens":120}
            """.replacingOccurrences(of: "\n", with: "")
        let event = """
            {"timestamp":"2026-12-19T10:00:00Z","type":"event_msg","payload":{
            "type":"token_count","info":{"total_token_usage":\(counters),"last_token_usage":\(counters)}}}
            """.replacingOccurrences(of: "\n", with: "")
        data.append(Data((event + "\n").utf8))
        _ = try legacy.write(data, path: "sessions/legacy.jsonl")
        let reader = CodexUsageReader()
        let result = try await reader.read(from: [legacy.root, direct.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 1)
        XCTAssertEqual(result.history.records.first?.tokens.total, 120)
        XCTAssertTrue(result.history.issues.isEmpty)
    }
}
