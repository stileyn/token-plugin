import Foundation
import Testing

private actor LocalReadGate {
    private(set) var count = 0
    private var isClosed = false
    private var pending: [Int: CheckedContinuation<OpenCodeReadSnapshot, Never>] = [:]

    func read() async -> OpenCodeReadSnapshot {
        guard !self.isClosed else {
            return OpenCodeReadSnapshot(records: [], issues: [])
        }
        self.count += 1
        let index = self.count
        return await withCheckedContinuation { self.pending[index] = $0 }
    }

    func complete(_ index: Int, records: [LocalUsageRecord]) {
        self.pending.removeValue(forKey: index)?.resume(
            returning: OpenCodeReadSnapshot(records: records, issues: [])
        )
    }

    func finish() {
        self.isClosed = true
        let waiting = Array(self.pending.values)
        self.pending.removeAll()
        for continuation in waiting {
            continuation.resume(returning: OpenCodeReadSnapshot(records: [], issues: []))
        }
    }

    func wait(for expected: Int) async throws {
        while self.count < expected {
            try await Task.sleep(for: .milliseconds(1))
        }
        try #require(self.count == expected)
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct LocalHistoryLifecycleTests {
    @Test
    func pendingDisableReplacementAndRemovalRejectLateResults() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let first = try SQLiteUsageFixture()
        let second = try SQLiteUsageFixture()
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { _, _ in
            await gate.read()
        }
        let history = context.coordinator(reader: reader)
        defer {
            history.remove()
            Task { await gate.finish() }
        }
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let firstRecord = try LocalRecordFixture(id: "first", date: date).record()
        let nextRecord = try LocalRecordFixture(id: "second", date: date, tokens: 240).record()
        history.choose(first.url)
        try await gate.wait(for: 1)
        await gate.complete(1, records: [firstRecord])
        try await context.settle(history)
        #expect(history.snapshot.periods.today.tokens == 120)
        let interrupted = try #require(history.refresh())
        try await gate.wait(for: 2)
        #expect(history.snapshot.periods.today.tokens == 120)
        #expect(history.isRefreshing)
        #expect(history.refresh() == nil)
        history.setEnabled(false)
        await gate.complete(2, records: [nextRecord])
        await interrupted.value
        #expect(history.source?.isEnabled == false)
        #expect(history.snapshot.periods.allUnavailable)
        let obsolete = try #require(history.setEnabled(true))
        try await gate.wait(for: 3)
        let replacement = try #require(history.choose(second.url))
        try await gate.wait(for: 4)
        #expect(history.snapshot.periods.today.tokensAvailable == false)
        await gate.complete(4, records: [nextRecord])
        await replacement.value
        let selected = history.source
        await gate.complete(3, records: [firstRecord])
        await obsolete.value
        #expect(history.source == selected)
        #expect(history.snapshot.periods.today.tokens == 240)
        history.remove()
        #expect(history.source == nil)
        #expect(history.snapshot.periods.allUnavailable)
        #expect(history.refresh() == nil)
        #expect(FileManager.default.fileExists(atPath: first.url.path))
        #expect(FileManager.default.fileExists(atPath: second.url.path))
    }

    @Test
    func midnightAndTimeZoneRebuildCachedRecordsAndPendingReadUsesCompletionDate() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { _, _ in
            await gate.read()
        }
        let history = context.coordinator(reader: reader)
        defer {
            history.remove()
            Task { await gate.finish() }
        }
        let record = try LocalRecordFixture(
            id: "reply", date: LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        ).record()
        history.choose(fixture.url)
        try await gate.wait(for: 1)
        context.now = try LocalUsageFixtures.date("2026-12-17T00:00:00Z")
        await gate.complete(1, records: [record])
        try await context.settle(history)
        #expect(history.snapshot.periods.today.requests == 0)
        #expect(history.snapshot.periods.sevenDays.requests == 1)
        context.calendar = try LocalUsageFixtures.calendar(timeZone: "Pacific/Honolulu")
        history.calendarChanged()
        try await context.settle(history)
        #expect(history.snapshot.periods.today.requests == 1)
        #expect(await gate.count == 1)
        history.setEnabled(false)
        history.calendarChanged()
        #expect(!history.isRefreshing)
        #expect(history.snapshot.periods.allUnavailable)
    }

    @Test
    func midnightDuringProjectionCannotPublishThePreviousDay() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let record = try LocalRecordFixture(
            id: "reply", date: LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        ).record()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { _, _ in
            OpenCodeReadSnapshot(records: [record], issues: [])
        }
        let before = context.now
        let after = try LocalUsageFixtures.date("2026-12-17T00:00:00Z")
        var clockReads = 0
        let history = LocalHistoryCoordinator(
            preferences: LocalSourcePreferences(defaults: context.defaults),
            reader: reader,
            now: {
                clockReads += 1
                return clockReads == 1 ? before : after
            },
            calendar: { context.calendar }
        )
        defer { history.remove() }
        let operation = try #require(history.choose(fixture.url))
        await operation.value
        #expect(history.snapshot.periods.today.requests == 0)
        #expect(history.snapshot.periods.sevenDays.requests == 1)
    }
}
