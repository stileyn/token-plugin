import Foundation
import XCTest

final class LocalDiscoveredCopiesTests: XCTestCase {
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
            CodexHistoryFixture.responses("root", replies: ["a", "b"], input: 100),
            path: "home/.codex/sessions/a.jsonl"
        )
        let copy = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a", "b"], input: 100),
            path: "support/orca/codex-accounts/copy/home/sessions/a.jsonl"
        )
        let copied = try self.resolve([direct, copy])
        let copyOnly = try self.summary(copied.records, issues: copied.issues)
        XCTAssertEqual(copyOnly.tokens, 240)
        XCTAssertEqual(copyOnly.requests, 2)
        XCTAssertEqual(copyOnly.sessions, 1)
        let extended = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a", "b", "c"], input: 100),
            path: "support/orca/codex-runtime-home/home/sessions/extended.jsonl"
        )
        let result = try self.resolve([direct, copy, extended])
        let summary = try self.summary(result.records, issues: result.issues)
        XCTAssertEqual(summary.tokens, 360)
        XCTAssertEqual(summary.requests, 3)
        XCTAssertEqual(summary.sessions, 1)
        XCTAssertEqual(summary.status, .complete)
        let independent = try fixture.write(
            CodexHistoryFixture.responses("independent", replies: ["a"], input: 100),
            path: "independent/sessions/a.jsonl"
        )
        let separate = try self.resolve([direct, extended, independent])
        let independentSummary = try self.summary(separate.records, issues: separate.issues)
        XCTAssertEqual(independentSummary.tokens, 480)
        XCTAssertEqual(independentSummary.requests, 4)
        XCTAssertEqual(independentSummary.sessions, 2)
        let disputed = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 101),
            path: "ambiguous/sessions/a.jsonl"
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
        let first = try await reader.read(from: [direct.url], limits: SQLiteUsageFixture.limits)
        let copy = try await reader.read(from: [managed.url], limits: SQLiteUsageFixture.limits)
        let copyOnly = try self.summary(first.history.records + copy.history.records, issues: [])
        XCTAssertEqual(copyOnly.tokens, 240)
        XCTAssertEqual(copyOnly.requests, 2)
        XCTAssertEqual(copyOnly.sessions, 1)
        try managed.assistant(id: "c", session: "root", sequence: 3)
        try managed.assistant(id: "independent", session: "independent", sequence: 1)
        let next = try await reader.read(from: [managed.url], limits: SQLiteUsageFixture.limits)
        let combined = try self.summary(first.history.records + next.history.records, issues: [])
        XCTAssertEqual(combined.tokens, 480)
        XCTAssertEqual(combined.requests, 4)
        XCTAssertEqual(combined.sessions, 2)
        XCTAssertEqual(combined.status, .complete)
        XCTAssertTrue(first.history.issues.isEmpty)
        XCTAssertTrue(next.history.issues.isEmpty)
    }
}
