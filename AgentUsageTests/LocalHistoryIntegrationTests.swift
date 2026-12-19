import Foundation
import XCTest

actor CountingLocalRead {
    private let reader = OpenCodeUsageReader()
    private(set) var count = 0
    private(set) var rootCounts: [Int] = []

    func read(_ urls: [URL], limits: OpenCodeReadLimits) async throws -> LocalStoreReadResult {
        self.count += 1
        self.rootCounts.append(urls.count)
        return try await self.reader.read(from: urls, limits: limits)
    }
}

@MainActor
final class LocalHistoryIntegrationTests: XCTestCase {
    private func populatedFixture() throws -> SQLiteUsageFixture {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "command", session: "root", sequence: 0)
        let goPayload = SQLiteUsageFixture.payload(current: true)
            .replacingOccurrences(of: "commandcode", with: "opencode-go")
        try fixture.message(
            SQLiteMessageFixture(
                id: "go",
                session: "root",
                sequence: 1,
                kind: "assistant",
                data: goPayload,
                current: true
            )
        )
        return fixture
    }

    func testDatabaseRefreshAndNavigationUseOneSnapshot() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try self.populatedFixture()
        let counting = CountingLocalRead()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { url, limits in
            try await counting.read(url, limits: limits)
        }
        let history = context.coordinator(reader: reader)
        defer { context.removeSources(history, kind: .openCode) }
        let model = DashboardModel(history: history, quota: nil)
        XCTAssertNil(history.selectedStores(.openCode).first)
        XCTAssertTrue(model.snapshot.periods.allUnavailable)
        XCTAssertFalse(model.refresh())
        let before = try Data(contentsOf: fixture.url)
        history.add(fixture.url, kind: .openCode)
        try await context.settle(history)
        for period in UsagePeriod.allCases {
            let usage = model.snapshot.periods.snapshot(for: period)
            XCTAssertEqual(usage.requests, 2)
            XCTAssertEqual(usage.tokens, 240)
            XCTAssertEqual(usage.rows.count, 2)
            XCTAssertEqual(usage.providers.reduce(0) { $0 + $1.tokens }, 240)
            model.selectPeriod(period)
            model.selectScope(.allDevices)
            model.showOverview()
        }
        let firstReadCount = await counting.count
        XCTAssertEqual(firstReadCount, 1)
        XCTAssertTrue(model.snapshot.providers.isEmpty)
        XCTAssertEqual(model.snapshot.accountPeriods, .empty)
        XCTAssertEqual(try Data(contentsOf: fixture.url), before)
        try fixture.assistant(id: "new", session: "root", sequence: 2)
        XCTAssertTrue(model.refresh())
        try await context.settle(history)
        XCTAssertEqual(model.snapshot.periods.today.tokens, 360)
        let refreshedReadCount = await counting.count
        XCTAssertEqual(refreshedReadCount, 2)
        let restored = context.coordinator(reader: reader)
        defer { context.removeSources(restored, kind: .openCode) }
        XCTAssertEqual(restored.selectedStores(.openCode).first?.isEnabled, true)
        XCTAssertNotNil(restored.refresh())
        try await context.settle(restored)
        XCTAssertEqual(restored.snapshot.periods.today.tokens, 360)
    }

    func testSummaryRotationKeepsSnapshotSelectionAndReadCount() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try self.populatedFixture()
        let counting = CountingLocalRead()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, limits in
            try await counting.read(roots, limits: limits)
        }
        let history = context.coordinator(reader: reader)
        defer { context.removeSources(history, kind: .openCode) }
        await history.add(fixture.url, kind: .openCode)?.value
        let model = DashboardModel(history: history, quota: nil)
        model.selectPeriod(.thirtyDays)
        model.selectScope(.allDevices)
        let snapshot = model.snapshot
        let selection = model.selection
        var rotation = HeaderRotation()
        rotation.updatePhrases(snapshot.presentationHeaderPhrases)
        for _ in 0..<(rotation.phrases.count * 2) {
            rotation.startTransition(reduceMotion: false)
            rotation.swap()
            rotation.finishTransition()
            XCTAssertEqual(model.snapshot, snapshot)
            XCTAssertEqual(model.selection, selection)
        }
        let reads = await counting.count
        XCTAssertEqual(reads, 1)
    }

    func testPartialEmptyAndLostSourceNeverInventSuccessfulZero() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "valid", session: "root", sequence: 0)
        let invalid = SQLiteUsageFixture.payload(current: true)
            .replacingOccurrences(of: "\"input\":30", with: "\"input\":true")
        try fixture.message(
            SQLiteMessageFixture(
                id: "invalid",
                session: "root",
                sequence: 1,
                kind: "assistant",
                data: invalid,
                current: true
            )
        )
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        defer { context.removeSources(history, kind: .openCode) }
        history.add(fixture.url, kind: .openCode)
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.status, .partial)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(history.snapshot.periods.today.isLowerBound)
        XCTAssertFalse(history.snapshot.periods.today.requestsAvailable)
        try fixture.execute("DELETE FROM session_message")
        XCTAssertNotNil(history.refresh())
        try await context.settle(history)
        XCTAssertTrue(history.snapshot.periods.allEmpty)
        XCTAssertEqual(history.snapshot.periods.today.displayedTokens, "0")
        try FileManager.default.removeItem(at: fixture.url)
        XCTAssertNotNil(history.refresh())
        try await context.settle(history)
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
        XCTAssertEqual(history.snapshot.periods.today.displayedTokens, "—")
        XCTAssertFalse(String(reflecting: history.snapshot).contains(fixture.directory.path))
    }

    func testNativeBookmarksRejectRemoteAndDirectorySelectionsWithoutReading() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let remote = try XCTUnwrap(URL(string: "https://example.invalid/history.sqlite"))
        await self.assertInvalidLocation(remote, reader: reader, expected: .outsideRoots)
        let fixture = try SQLiteUsageFixture()
        await self.assertInvalidLocation(fixture.directory, reader: reader, expected: .unavailable)
    }

    private func assertInvalidLocation(
        _ url: URL,
        reader: LocalHistoryReader,
        expected: LocalDiscoveryIssue
    ) async {
        do {
            _ = try await reader.prepare(url, kind: .openCode, stores: [])
            XCTFail("Expected rejection of a non-local or non-file source")
        } catch {
            XCTAssertEqual(error as? LocalDiscoveryIssue, expected)
        }
    }
}
