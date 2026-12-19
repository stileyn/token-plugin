import Foundation
import SwiftUI
import XCTest

@MainActor
final class CodexDashboardIntegrationTests: XCTestCase {
    private func codexFixture() throws -> CodexHistoryFixture {
        let fixture = try CodexHistoryFixture()
        let counters = """
            {"input_tokens":100,"cached_input_tokens":60,"output_tokens":20,
            "reasoning_output_tokens":5,"total_tokens":120}
            """.replacingOccurrences(of: "\n", with: "")
        let response = """
            {"timestamp":"2026-12-16T10:00:00Z","type":"token_usage_record","payload":{
            "thread_id":"root","root_turn_id":"turn","response_id":"reply","model":"codex-model",
            "usage":\(counters),"thread_token_usage":\(counters)}}
            """.replacingOccurrences(of: "\n", with: "")
        let metadata = """
            {"timestamp":"2026-12-16T10:00:00Z","type":"session_meta","payload":{"id":"root","model_provider":"openai"}}
            """
        let content = metadata + "\n" + response
        _ = try fixture.write(
            Data(content.utf8),
            path: "archived_sessions/a.jsonl.zst",
            compressed: true
        )
        return fixture
    }

    private func openCodeFixture() throws -> SQLiteUsageFixture {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "reply", session: "root", sequence: 0)
        return fixture
    }

    func testIndependentOptInRestorationPeriodsAndRemovalUseRealArchiveReader() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let openCode = try self.openCodeFixture()
        let codex = try self.codexFixture()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .codex)
            context.removeSources(history, kind: .openCode)
        }
        XCTAssertNil(history.selectedStores(.codex).first)
        XCTAssertNil(context.defaults.object(forKey: LocalHistorySource.codex.preferenceKey))
        history.add(openCode.url, kind: .openCode)
        try await context.settle(history)
        let peer = history.selectedStores(.openCode).first
        history.add(codex.root, kind: .codex)
        try await context.settle(history)
        XCTAssertEqual(history.selectedStores(.openCode).first, peer)
        let model = DashboardModel(history: history, quota: nil)
        for period in UsagePeriod.allCases {
            model.selectPeriod(period)
            let usage = model.snapshot.periods.snapshot(for: period)
            XCTAssertEqual(usage.tokens, 240)
            XCTAssertEqual(usage.requests, 2)
            XCTAssertTrue(usage.requestsAvailable)
            XCTAssertEqual(usage.rows.count, 2)
        }
        XCTAssertTrue(model.snapshot.providers.isEmpty)
        XCTAssertEqual(model.snapshot.accountPeriods, .empty)
        let restored = context.coordinator(reader: reader)
        defer {
            context.removeSources(restored, kind: .codex)
            context.removeSources(restored, kind: .openCode)
        }
        restored.refresh()
        try await context.settle(restored)
        XCTAssertEqual(restored.snapshot.periods.today.tokens, 240)
        history.setEnabled(false, key: try context.firstKey(history, kind: .codex))
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertEqual(history.selectedStores(.openCode).first, peer)
        context.removeSources(history, kind: .codex)
        try await context.settle(history)
        XCTAssertNil(history.selectedStores(.codex).first)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(FileManager.default.fileExists(atPath: codex.root.path))
    }

    func testFailedSourcePreservesOnlyCurrentVerifiedPeerAsPartialLowerBound() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let openCode = try self.openCodeFixture()
        let codex = try self.codexFixture()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .codex)
            context.removeSources(history, kind: .openCode)
        }
        history.add(openCode.url, kind: .openCode)
        try await context.settle(history)
        history.add(codex.root, kind: .codex)
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 240)
        let lastGood = context.now
        context.now = context.now.addingTimeInterval(600)
        let archiveDirectory = codex.root.appendingPathComponent("archived_sessions")
        try FileManager.default.removeItem(at: archiveDirectory)
        history.refresh()
        try await context.settle(history)
        let codexFailure = history.snapshot.periods.today
        XCTAssertEqual(codexFailure.tokens, 120)
        XCTAssertTrue(codexFailure.isLowerBound)
        XCTAssertFalse(codexFailure.requestsAvailable)
        XCTAssertTrue(codexFailure.unavailableSources.contains("Codex store 1 history unavailable"))
        XCTAssertEqual(history.selectedStores(.openCode).first?.isEnabled, true)
        XCTAssertEqual(history.selectedStores(.codex).first?.isEnabled, true)
        let stale = try XCTUnwrap(context.summary(history, kind: .codex))
        XCTAssertTrue(stale.isStale)
        XCTAssertEqual(stale.lastSuccessfulAt, lastGood)
        XCTAssertEqual(stale.tokens, 120)
        let host = NSHostingController(rootView: LocalHistorySettingsView(history: history))
        let size = host.sizeThatFits(in: CGSize(width: 240, height: 1_000))
        XCTAssertLessThanOrEqual(size.width, 240)
        XCTAssertTrue(size.height.isFinite)
        XCTAssertGreaterThan(size.height, 0)
        let replacement = try self.codexFixture()
        history.add(replacement.root, kind: .codex)
        XCTAssertEqual(context.summary(history, kind: .codex)?.isStale, true)
        try await context.settle(history)
        let added = try XCTUnwrap(history.selectedStores(.codex).last)
        let addedKey = LocalHistoryStoreKey(kind: .codex, id: added.id)
        XCTAssertEqual(history.selectedStores(.codex).count, 2)
        XCTAssertEqual(history.sourceSummaries[addedKey]?.isStale, false)
        XCTAssertEqual(history.sourceSummaries[addedKey]?.lastSuccessfulAt, context.now)
        history.setEnabled(false, key: try context.firstKey(history, kind: .codex))
        XCTAssertNil(context.summary(history, kind: .codex))
        XCTAssertNotNil(history.sourceSummaries[addedKey])
    }

    func testOpenCodeFailureRetainsOnlyCodexCurrentTotalsAndSeparateStaleSummary() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let openCode = try self.openCodeFixture()
        let codex = try self.codexFixture()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .codex)
            context.removeSources(history, kind: .openCode)
        }
        history.add(openCode.url, kind: .openCode)
        try await context.settle(history)
        history.add(codex.root, kind: .codex)
        try await context.settle(history)
        try Data("invalid SQLite".utf8).write(to: openCode.url)
        history.refresh()
        try await context.settle(history)
        let openCodeFailure = history.snapshot.periods.today
        XCTAssertEqual(openCodeFailure.tokens, 120)
        XCTAssertTrue(openCodeFailure.isLowerBound)
        XCTAssertFalse(openCodeFailure.requestsAvailable)
        XCTAssertTrue(
            openCodeFailure.unavailableSources.contains("OpenCode store 1 history unavailable")
        )
        XCTAssertEqual(openCodeFailure.rows.map(\.name), ["codex-model"])
        XCTAssertEqual(context.summary(history, kind: .openCode)?.isStale, true)
        XCTAssertEqual(context.summary(history, kind: .openCode)?.tokens, 120)
    }

    func testPerFileAndGlobalLimitsStayNamedWhenCodexIsOnlySource() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let home = try CodexHistoryFixture()
        let standard = CodexReadLimits.standard
        let data = Data(String(repeating: "x", count: standard.maximumRecordBytes + 1).utf8)
        _ = try home.write(data, path: "sessions/oversized.jsonl")
        let bounded = CodexReadLimits(
            timeout: standard.timeout,
            maximumFiles: standard.maximumFiles,
            maximumInputBytes: 1,
            maximumExpandedBytes: standard.maximumExpandedBytes,
            maximumRecordBytes: standard.maximumRecordBytes,
            maximumRecords: standard.maximumRecords,
            chunkBytes: standard.chunkBytes,
            maximumWindowLog: standard.maximumWindowLog
        )
        let sqlite = OpenCodeUsageReader()
        let codex = CodexUsageReader()
        for (limits, reason) in [
            (standard, "Codex file limit reached"), (bounded, "Codex read limit reached"),
        ] {
            let reader = LocalHistoryReader(
                limits: SQLiteUsageFixture.limits,
                codexLimits: limits,
                readRecords: { urls, limits in try await sqlite.read(from: urls, limits: limits) },
                readCodexRecords: { urls, limits in try await codex.read(from: urls, limits: limits)
                }
            )
            let history = context.coordinator(reader: reader)
            defer { context.removeSources(history, kind: .codex) }
            history.add(home.root, kind: .codex)
            try await context.settle(history)
            XCTAssertTrue(history.status.contains(reason))
            XCTAssertTrue(history.snapshot.periods.today.unavailableSources.contains(reason))
            XCTAssertFalse(history.snapshot.periods.today.tokensAvailable)
            XCTAssertFalse(history.snapshot.periods.today.requestsAvailable)
            XCTAssertNil(context.summary(history, kind: .codex))
        }
    }
}
