import Foundation
import XCTest

final class CodexUsageReaderTests: XCTestCase {
    private func counters(_ multiplier: Int = 1) -> String {
        """
        {"input_tokens":\(100 * multiplier),"cached_input_tokens":\(60 * multiplier),
        "output_tokens":\(20 * multiplier),"reasoning_output_tokens":\(5 * multiplier),
        "total_tokens":\(120 * multiplier)}
        """
    }

    private func line(_ type: String, _ payload: String) -> String {
        """
        {"timestamp":"2026-12-19T10:00:00Z","type":"\(type)","payload":\(payload)}
        """.replacingOccurrences(of: "\n", with: "")
    }

    private func session(_ id: String, extra: String = "") -> String {
        self.line("session_meta", "{\"id\":\"\(id)\",\"model_provider\":\"openai\"\(extra)}")
    }

    private func response(
        _ id: String, thread: String = "root", model: String = "model-a", total: Int = 1
    ) -> String {
        self.line(
            "token_usage_record",
            """
            {"thread_id":"\(thread)","response_id":"\(id)","root_turn_id":"turn",
            "model":"\(model)","usage":\(self.counters()),"thread_token_usage":\(self.counters(total))}
            """
        )
    }

    private func legacy(_ total: Int) -> String {
        self.line(
            "event_msg",
            """
            {"type":"token_count","info":{"total_token_usage":\(self.counters(total)),
            "last_token_usage":\(self.counters())}}
            """
        )
    }

    private func data(_ lines: [String]) -> Data {
        Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    func testResumedParserPreservesModelProvenanceAndCumulativeProgression() throws {
        let prefix = [
            self.session("root"), self.line("turn_context", "{\"model\":\"checkpoint-model\"}"),
            self.legacy(1),
        ]
        let suffix = [self.legacy(1), self.legacy(2), self.response("exact", total: 3)]
        let first = CodexFileUsage(isArchive: false)
        for line in prefix { first.consume(Data(line.utf8)) }
        let encoded = try JSONEncoder().encode(first.resumeState)
        let resumed = CodexFileUsage(isArchive: false)
        resumed.restore(try JSONDecoder().decode(CodexUsageResumeState.self, from: encoded))
        for line in suffix { resumed.consume(Data(line.utf8)) }
        let complete = CodexFileUsage(isArchive: false)
        for line in prefix + suffix { complete.consume(Data(line.utf8)) }
        XCTAssertEqual(
            (first.observations + resumed.observations).map(\.record),
            complete.observations.map(\.record)
        )
        XCTAssertEqual(resumed.observations.count, 2)
        XCTAssertEqual(resumed.observations.first?.record.modelID, "checkpoint-model")
        XCTAssertEqual(resumed.resumeState, complete.resumeState)
        XCTAssertEqual(resumed.issues, complete.issues)
    }

    func testArchiveOnlyFirstRunKeepsModelsIndependentEqualRepliesAndReplay() async throws {
        let fixture = try CodexHistoryFixture()
        let content = self.data([
            self.session("root"), self.response("a"),
            self.response("b", model: "model-b", total: 2),
        ])
        let archive = try fixture.write(
            content, path: "archived_sessions/a.jsonl.zst", compressed: true
        )
        _ = try fixture.write(content, path: "sessions/copy.jsonl")
        let reader = CodexUsageReader()
        let result = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertTrue(result.history.issues.isEmpty)
        XCTAssertEqual(result.history.records.count, 2)
        XCTAssertEqual(result.history.records.reduce(0) { $0 + $1.tokens.total }, 240)
        XCTAssertEqual(Set(result.history.records.compactMap(\.modelID)), ["model-a", "model-b"])
        let replay = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(
            Set(replay.history.records.map(\.identity)), Set(result.history.records.map(\.identity))
        )
        XCTAssertEqual(try Data(contentsOf: archive), try CodexHistoryFixture.compress(content))
        let contents = try FileManager.default.subpathsOfDirectory(atPath: fixture.root.path)
        XCTAssertFalse(contents.contains("archived_sessions/a.jsonl"))
    }

    func testPlainDuplicatesCoexistWithArchiveOnlyRepliesAndDamagedTailGap() async throws {
        let fixture = try CodexHistoryFixture()
        let plain = try fixture.write(
            self.data([self.session("root"), self.response("plain")]), path: "sessions/a.jsonl"
        )
        _ = try fixture.write(
            self.data([
                self.session("root"), self.response("plain"), self.response("archive-b"),
            ]),
            path: "sessions/a.jsonl.zst",
            compressed: true
        )
        let reader = CodexUsageReader()
        let initial = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(
            Set(initial.history.records.map(\.identity.responseID)),
            ["response:plain", "response:archive-b"]
        )
        try Data("damaged\n".utf8).write(to: plain)
        let fallback = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(fallback.history.records.count, 2)
        XCTAssertTrue(fallback.history.issues.contains("Codex invalid record"))
    }

    func testModernLegacyTwinsAndRepeatedTotalsCountEachResponseOnce() async throws {
        let fixture = try CodexHistoryFixture()
        _ = try fixture.write(
            self.data([
                self.session("root"), self.response("a"), self.legacy(1), self.legacy(1),
                self.response("b", model: "model-b", total: 2), self.legacy(2),
            ]),
            path: "sessions/a.jsonl"
        )
        let result = try await CodexUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertTrue(result.history.issues.isEmpty)
        XCTAssertEqual(result.history.records.count, 2)
        XCTAssertEqual(result.history.records.reduce(0) { $0 + $1.tokens.total }, 240)
    }

    func testLegacyProgressionRetainsKnownPrefixAndRejectsResetAndEstimate() async throws {
        let fixture = try CodexHistoryFixture()
        let estimate = self.line(
            "event_msg",
            """
            {"type":"token_count","info":{"total_token_usage":\(self.counters(2)),
            "last_token_usage":{"input_tokens":0,"cached_input_tokens":0,"output_tokens":0,
            "reasoning_output_tokens":0,"total_tokens":999}}}
            """
        )
        _ = try fixture.write(
            self.data([
                self.session("root"), self.line("turn_context", "{\"model\":\"legacy-model\"}"),
                self.legacy(1), self.legacy(2), estimate, self.legacy(1),
                self.response("new", total: 3),
            ]),
            path: "sessions/a.jsonl"
        )
        let result = try await CodexUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 3)
        XCTAssertFalse(result.history.issues.isEmpty)
        XCTAssertEqual(result.history.records.reduce(0) { $0 + $1.tokens.total }, 360)
    }

    func testMalformedMetadataDamagedArchiveAndLinksRetainOnlyVerifiedPeers() async throws {
        let fixture = try CodexHistoryFixture()
        let invalid = self.response("invalid").replacingOccurrences(
            of: "\"input_tokens\":100", with: "\"input_tokens\":true"
        )
        _ = try fixture.write(
            self.data([
                self.session("root"), self.response("valid"), invalid, self.response(""),
                self.response("missing-date").replacingOccurrences(
                    of: "2026-12-19T10:00:00Z", with: "invalid"
                ),
            ]),
            path: "sessions/valid.jsonl"
        )
        _ = try fixture.write(Data("damaged".utf8), path: "archived_sessions/bad.jsonl.zst")
        let outside = try fixture.write(
            self.data([self.session("outside"), self.response("private", thread: "outside")]),
            path: "excluded.jsonl"
        )
        let link = fixture.root.appendingPathComponent("sessions/link.jsonl")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        let result = try await CodexUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.map(\.identity.responseID), ["response:valid"])
        XCTAssertTrue(result.history.issues.contains("Codex invalid record"))
        XCTAssertTrue(result.history.issues.contains("Codex unreadable or damaged history"))
        XCTAssertTrue(result.history.issues.contains("Codex symbolic link excluded"))
    }

    func testForkCopiesUseOriginalIdentityAndRetainGenuineChildResponses() async throws {
        let fixture = try CodexHistoryFixture()
        _ = try fixture.write(
            self.data([self.session("root"), self.response("inherited")]),
            path: "sessions/root.jsonl"
        )
        _ = try fixture.write(
            self.data([
                self.session("child", extra: ",\"forked_from_id\":\"root\""),
                self.response("inherited"), self.response("new", thread: "child"),
                self.legacy(1),
            ]),
            path: "sessions/child.jsonl"
        )
        let result = try await CodexUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 2)
        XCTAssertEqual(Set(result.history.records.map(\.identity.sessionID)), ["root", "child"])
        XCTAssertTrue(result.history.issues.contains("Codex ambiguous legacy progression"))
        XCTAssertFalse(result.history.issues.contains("Codex conflicting response copies"))
    }

    func testConflictingReasoningCountersAreNotHiddenByEqualNormalizedTotals() async throws {
        let fixture = try CodexHistoryFixture()
        let first = self.data([self.session("root"), self.response("same")])
        let changed = self.response("same").replacingOccurrences(
            of: "\"reasoning_output_tokens\":5", with: "\"reasoning_output_tokens\":6"
        )
        _ = try fixture.write(first, path: "sessions/first.jsonl")
        _ = try fixture.write(
            self.data([self.session("root"), changed]), path: "sessions/second.jsonl"
        )
        let result = try await CodexUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertTrue(result.history.records.isEmpty)
        XCTAssertTrue(result.history.issues.contains("Codex conflicting response copies"))
    }

    func testStableTornPlainTailRetainsNewCompleteReplyBeyondOlderArchive() async throws {
        let fixture = try CodexHistoryFixture()
        let older = self.data([self.session("root"), self.response("a")])
        let active =
            self.data([self.session("root"), self.response("a"), self.response("b", total: 2)])
            + Data("{\"type\":\"token_usage_record\"".utf8)
        let plain = try fixture.write(active, path: "sessions/a.jsonl")
        _ = try fixture.write(older, path: "sessions/a.jsonl.zst", compressed: true)
        let reader = CodexUsageReader()
        let partial = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(partial.history.records.count, 2)
        XCTAssertFalse(partial.history.issues.isEmpty)
        let completed = self.data([
            self.session("root"), self.response("a"), self.response("b", total: 2),
            self.response("c", total: 3),
        ])
        try completed.write(to: plain)
        let refreshed = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(refreshed.history.records.count, 3)
        XCTAssertTrue(refreshed.history.issues.isEmpty)
        try Data().write(to: plain)
        let emptyPlain = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(emptyPlain.history.records.count, 1)
    }

    func testGuardianRequiresParentProvenanceAndDoesNotCollapseUnrelatedThreads() async throws {
        let fixture = try CodexHistoryFixture()
        let forwarded = self.line(
            "event_msg",
            """
            {"type":"raw_response_completed","response_id":"shared",
            "guardian":{"parent_turn_id":"turn","model":"model-a"},"token_usage":\(self.counters())}
            """
        )
        _ = try fixture.write(
            self.data([self.session("parent"), forwarded]), path: "sessions/parent.jsonl"
        )
        _ = try fixture.write(
            self.data([
                self.session("child", extra: ",\"parent_thread_id\":\"parent\""),
                self.response("shared", thread: "child"),
            ]),
            path: "sessions/child.jsonl"
        )
        _ = try fixture.write(
            self.data([self.session("unrelated"), self.response("shared", thread: "unrelated")]),
            path: "sessions/unrelated.jsonl"
        )
        let reader = CodexUsageReader()
        let proven = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertTrue(proven.history.issues.isEmpty)
        XCTAssertEqual(proven.history.records.count, 2)
        let childURL = fixture.root.appendingPathComponent("sessions/child.jsonl")
        try FileManager.default.removeItem(at: childURL)
        let ambiguous = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(ambiguous.history.records.count, 1)
        XCTAssertFalse(ambiguous.history.issues.isEmpty)
    }
}
