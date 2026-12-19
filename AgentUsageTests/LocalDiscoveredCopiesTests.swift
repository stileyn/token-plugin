import Foundation
import XCTest

final class LocalDiscoveredCopiesTests: XCTestCase {
    private func codexData(_ session: String, replies: [String], input: Int = 100) -> Data {
        let metadata = """
            {"type":"session_meta","payload":{"id":"\(session)","model_provider":"openai"}}
            """
        let counters = """
            {"input_tokens":\(input),"cached_input_tokens":60,"output_tokens":20,
            "reasoning_output_tokens":5,"total_tokens":\(input + 20)}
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

    private func summary(
        _ records: [LocalUsageRecord], issues: Set<String>
    ) throws -> LocalPeriodSummary {
        let aggregation = try LocalHistoryAggregation(
            calendar: LocalUsageFixtures.calendar(),
            now: LocalUsageFixtures.date("2026-12-19T12:00:00Z"),
            mapping: LocalProviderMapping(customAliases: [:])
        )
        return try aggregation.summarize(records, period: .allTime, sourceGaps: issues.sorted())
    }

    private func resolve(_ urls: [URL]) throws -> CodexReadSnapshot {
        let budget = try CodexReadBudget(limits: .standard)
        var observations: [CodexUsageObservation] = []
        var issues: Set<String> = []
        for url in urls {
            let usage = CodexFileUsage(isArchive: false)
            try CodexUsageReader.readNativeStream(
                url, compressed: false, budget: budget, consume: usage.consume
            )
            observations.append(contentsOf: usage.observations)
            issues.formUnion(usage.issues)
        }
        return try CodexUsageResolution(budget: budget).resolve(observations, issues: issues)
    }

    func testCodexDirectAndManagedCopiesUseExistingStreamResolutionBoundary() throws {
        let fixture = try CodexHistoryFixture()
        let direct = try fixture.write(
            self.codexData("root", replies: ["a", "b"]), path: "home/.codex/sessions/a.jsonl"
        )
        let copy = try fixture.write(
            self.codexData("root", replies: ["a", "b"]),
            path: "support/orca/codex-accounts/copy/home/sessions/a.jsonl"
        )
        let copied = try self.resolve([direct, copy])
        let copyOnly = try self.summary(copied.records, issues: copied.issues)
        XCTAssertEqual(copyOnly.tokens, 240)
        XCTAssertEqual(copyOnly.requests, 2)
        XCTAssertEqual(copyOnly.sessions, 1)
        let extended = try fixture.write(
            self.codexData("root", replies: ["a", "b", "c"]),
            path: "support/orca/codex-runtime-home/home/sessions/extended.jsonl"
        )
        let result = try self.resolve([direct, copy, extended])
        let summary = try self.summary(result.records, issues: result.issues)
        XCTAssertEqual(summary.tokens, 360)
        XCTAssertEqual(summary.requests, 3)
        XCTAssertEqual(summary.sessions, 1)
        XCTAssertEqual(summary.status, .complete)
        let independent = try fixture.write(
            self.codexData("independent", replies: ["a"]), path: "independent/sessions/a.jsonl"
        )
        let separate = try self.resolve([direct, extended, independent])
        let independentSummary = try self.summary(separate.records, issues: separate.issues)
        XCTAssertEqual(independentSummary.tokens, 480)
        XCTAssertEqual(independentSummary.requests, 4)
        XCTAssertEqual(independentSummary.sessions, 2)
        let disputed = try fixture.write(
            self.codexData("root", replies: ["a"], input: 101), path: "ambiguous/sessions/a.jsonl"
        )
        let conflict = try self.resolve([direct, extended, disputed])
        let partial = try self.summary(conflict.records, issues: conflict.issues)
        XCTAssertEqual(partial.tokens, 240)
        XCTAssertEqual(partial.requests, 2)
        XCTAssertEqual(partial.status, .partial)
        XCTAssertNil(partial.sessions)
    }

    func testIsolatedOpenCodeCopiesReconcileAtExistingAggregationBoundary() async throws {
        let direct = try SQLiteUsageFixture()
        let managed = try SQLiteUsageFixture()
        for database in [direct, managed] {
            try database.schema(legacy: false, current: true)
            try database.assistant(id: "a", session: "root", sequence: 1)
            try database.assistant(id: "b", session: "root", sequence: 2)
        }
        let reader = OpenCodeUsageReader()
        let first = try await reader.read(from: direct.url, limits: SQLiteUsageFixture.limits)
        let copy = try await reader.read(from: managed.url, limits: SQLiteUsageFixture.limits)
        let copyOnly = try self.summary(first.records + copy.records, issues: [])
        XCTAssertEqual(copyOnly.tokens, 240)
        XCTAssertEqual(copyOnly.requests, 2)
        XCTAssertEqual(copyOnly.sessions, 1)
        try managed.assistant(id: "c", session: "root", sequence: 3)
        try managed.assistant(id: "independent", session: "independent", sequence: 1)
        let next = try await reader.read(from: managed.url, limits: SQLiteUsageFixture.limits)
        let combined = try self.summary(first.records + next.records, issues: [])
        XCTAssertEqual(combined.tokens, 480)
        XCTAssertEqual(combined.requests, 4)
        XCTAssertEqual(combined.sessions, 2)
        XCTAssertEqual(combined.status, .complete)
        XCTAssertTrue(first.issues.isEmpty)
        XCTAssertTrue(next.issues.isEmpty)
    }
}
