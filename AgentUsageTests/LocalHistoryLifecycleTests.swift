import Foundation
import XCTest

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

    func wait(for expected: Int, deadline: ContinuousClock.Instant) async throws {
        while self.count < expected {
            guard ContinuousClock.now < deadline else {
                throw LocalHistoryTestSetupError.timeout
            }
            try await Task.sleep(for: .milliseconds(1))
        }
        guard self.count == expected else {
            throw LocalHistoryTestSetupError.unexpectedReadCount
        }
    }
}

@MainActor
final class LocalHistoryLifecycleTests: XCTestCase {
    func testPendingDisableReplacementAndRemovalRejectLateResults() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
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
        try await gate.wait(for: 1, deadline: context.deadline)
        await gate.complete(1, records: [firstRecord])
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        let interrupted = try XCTUnwrap(history.refresh())
        try await gate.wait(for: 2, deadline: context.deadline)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(history.isRefreshing)
        XCTAssertNil(history.refresh())
        history.setEnabled(false)
        await gate.complete(2, records: [nextRecord])
        await interrupted.value
        XCTAssertEqual(history.source?.isEnabled, false)
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
        let obsolete = try XCTUnwrap(history.setEnabled(true))
        try await gate.wait(for: 3, deadline: context.deadline)
        let replacement = try XCTUnwrap(history.choose(second.url))
        try await gate.wait(for: 4, deadline: context.deadline)
        XCTAssertFalse(history.snapshot.periods.today.tokensAvailable)
        await gate.complete(4, records: [nextRecord])
        await replacement.value
        let selected = history.source
        await gate.complete(3, records: [firstRecord])
        await obsolete.value
        XCTAssertEqual(history.source, selected)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 240)
        history.remove()
        XCTAssertNil(history.source)
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
        XCTAssertNil(history.refresh())
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.url.path))
    }

    func testCalendarChangesUseCachedRecordsAndCompletionDate() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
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
        try await gate.wait(for: 1, deadline: context.deadline)
        context.now = try LocalUsageFixtures.date("2026-12-17T00:00:00Z")
        await gate.complete(1, records: [record])
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.requests, 0)
        XCTAssertEqual(history.snapshot.periods.sevenDays.requests, 1)
        context.calendar = try LocalUsageFixtures.calendar(timeZone: "Pacific/Honolulu")
        history.calendarChanged()
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.requests, 1)
        let completedReadCount = await gate.count
        XCTAssertEqual(completedReadCount, 1)
        history.setEnabled(false)
        history.calendarChanged()
        XCTAssertFalse(history.isRefreshing)
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
    }

    func testMidnightDuringProjectionCannotPublishThePreviousDay() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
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
        let operation = try XCTUnwrap(history.choose(fixture.url))
        await operation.value
        XCTAssertEqual(history.snapshot.periods.today.requests, 0)
        XCTAssertEqual(history.snapshot.periods.sevenDays.requests, 1)
    }
}
