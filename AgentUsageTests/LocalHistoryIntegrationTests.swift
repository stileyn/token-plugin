import Foundation
import Testing

private actor CountingLocalRead {
    private let reader = OpenCodeUsageReader()
    private(set) var count = 0

    func read(_ url: URL, limits: OpenCodeReadLimits) async throws -> OpenCodeReadSnapshot {
        self.count += 1
        return try await self.reader.read(from: url, limits: limits)
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct LocalHistoryIntegrationTests {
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

    @Test
    func selectedDatabaseFeedsAllPeriodsAndRefreshWithoutNavigationReads() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try self.populatedFixture()
        let counting = CountingLocalRead()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { url, limits in
            try await counting.read(url, limits: limits)
        }
        let history = context.coordinator(reader: reader)
        defer { history.remove() }
        let model = DashboardModel(history: history)
        #expect(history.source == nil)
        #expect(model.snapshot.periods.allUnavailable)
        #expect(!model.refresh())
        let before = try Data(contentsOf: fixture.url)
        history.choose(fixture.url)
        try await context.settle(history)
        for period in UsagePeriod.allCases {
            let usage = model.snapshot.periods.snapshot(for: period)
            #expect(usage.requests == 2)
            #expect(usage.tokens == 240)
            #expect(usage.rows.count == 2)
            #expect(usage.providers.reduce(0) { $0 + $1.tokens } == 240)
            model.selectPeriod(period)
            model.selectScope(.allDevices)
            model.showOverview()
        }
        #expect(await counting.count == 1)
        #expect(model.snapshot.providers.isEmpty)
        #expect(model.snapshot.accountPeriods == .empty)
        #expect(try Data(contentsOf: fixture.url) == before)
        try fixture.assistant(id: "new", session: "root", sequence: 2)
        #expect(model.refresh())
        try await context.settle(history)
        #expect(model.snapshot.periods.today.tokens == 360)
        #expect(await counting.count == 2)
        let restored = context.coordinator(reader: reader)
        defer { restored.remove() }
        #expect(restored.source?.isEnabled == true)
        #expect(restored.refresh() != nil)
        try await context.settle(restored)
        #expect(restored.snapshot.periods.today.tokens == 360)
    }

    @Test
    func partialEmptyAndLostSourceNeverInventSuccessfulZero() async throws {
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
        defer { history.remove() }
        history.choose(fixture.url)
        try await context.settle(history)
        #expect(history.snapshot.periods.today.status == .partial)
        #expect(history.snapshot.periods.today.tokens == 120)
        #expect(history.snapshot.periods.today.isLowerBound)
        #expect(!history.snapshot.periods.today.requestsAvailable)
        try fixture.execute("DELETE FROM session_message")
        #expect(history.refresh() != nil)
        try await context.settle(history)
        #expect(history.snapshot.periods.allEmpty)
        #expect(history.snapshot.periods.today.displayedTokens == "0")
        try FileManager.default.removeItem(at: fixture.url)
        #expect(history.refresh() != nil)
        try await context.settle(history)
        #expect(history.snapshot.periods.allUnavailable)
        #expect(history.snapshot.periods.today.displayedTokens == "—")
        #expect(!String(reflecting: history.snapshot).contains(fixture.directory.path))
    }

    @Test
    func nativeBookmarksRejectRemoteAndDirectorySelectionsWithoutReading() async throws {
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let remote = try #require(URL(string: "https://example.invalid/history.sqlite"))
        await #expect(throws: LocalStoreError.invalidLocation) {
            try await reader.selection(for: remote)
        }
        let fixture = try SQLiteUsageFixture()
        await #expect(throws: LocalStoreError.invalidLocation) {
            try await reader.selection(for: fixture.directory)
        }
    }
}
