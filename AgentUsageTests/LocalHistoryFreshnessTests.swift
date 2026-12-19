import Foundation
import XCTest

@MainActor
final class LocalHistoryFreshnessTests: XCTestCase {
    func testNextVisibleDelayUsesRemainingFreshnessAndNeverSpinsWhenDue() {
        let policy = LocalHistoryRefreshPolicy.standard
        let completion = ContinuousClock.now
        var freshness = LocalHistoryFreshness(policy: policy)
        XCTAssertEqual(freshness.delay(at: completion), policy.visibleInterval)
        freshness.lastRead = completion
        let half = policy.visibleInterval / 2
        XCTAssertEqual(freshness.delay(at: completion.advanced(by: half)), half)
        XCTAssertEqual(
            freshness.delay(at: completion.advanced(by: policy.visibleInterval)),
            policy.visibleInterval
        )
    }

    func testOpeningAndManualJoinReadAndWakeBurstForcesOneNewGeneration() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let gate = LocalReadGate()
        defer { Task { await gate.finish() } }
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, _ in
            try await gate.read(from: roots)
        }
        let history = context.coordinator(reader: reader)
        defer { history.panelClosed() }
        history.add(fixture.url, kind: .openCode)
        try await gate.wait(for: 1, deadline: context.deadline)
        history.panelOpened()
        XCTAssertNil(history.refresh())
        let wake = history.didWake()
        XCTAssertNotNil(wake)
        XCTAssertNil(history.didWake())
        XCTAssertNil(history.didWake())
        try await gate.wait(for: 2, deadline: context.deadline)
        await gate.complete(
            1,
            records: [try LocalRecordFixture(id: "old", date: context.now).record()]
        )
        await gate.complete(
            2,
            records: [try LocalRecordFixture(id: "new", date: context.now, tokens: 240).record()]
        )
        await wake?.value
        XCTAssertFalse(history.isRefreshing)
        XCTAssertEqual(history.snapshot.periods.today.requests, 1)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 240)
        history.panelOpened()
        try await context.settle(history)
        let reads = await gate.count
        XCTAssertEqual(reads, 2)
    }

    func testWakeDuringConsentWaitsAndDoesNotDiscardSelection() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let gate = LocalReadGate()
        defer { Task { await gate.finish() } }
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, _ in
            try await gate.read(from: roots)
        }
        let choice = try await reader.prepare(fixture.url, kind: .openCode, stores: [])
        let history = context.coordinator(reader: reader)
        let consent = history.prepare(kind: .openCode) {
            _ = await gate.read()
            try Task.checkCancellation()
            return choice
        }
        try await gate.wait(for: 1, deadline: context.deadline)
        XCTAssertNil(history.didWake())
        XCTAssertNil(history.didWake())
        await gate.complete(1, records: [])
        try await gate.wait(for: 2, deadline: context.deadline)
        XCTAssertNil(history.didWake())
        await gate.complete(
            2,
            records: [try LocalRecordFixture(id: "new", date: context.now, tokens: 240).record()]
        )
        await consent?.value
        try await context.settle(history)
        XCTAssertEqual(history.selectedStores(.openCode), [choice])
        XCTAssertEqual(history.snapshot.periods.today.requests, 1)
        let count = await gate.count
        XCTAssertEqual(count, 2)
    }

    func testVisibleIntervalReadsUntilCloseAndReopenCoalesces() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let gate = LocalReadGate()
        defer { Task { await gate.finish() } }
        let policy = LocalHistoryRefreshPolicy(visibleInterval: .milliseconds(5))
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, _ in
            try await gate.read(from: roots)
        }
        let history = LocalHistoryCoordinator(
            preferences: LocalSourcePreferences(defaults: context.defaults),
            reader: reader,
            policy: policy,
            now: { context.now },
            calendar: { context.calendar }
        )
        defer { history.panelClosed() }
        history.add(fixture.url, kind: .openCode)
        try await gate.wait(for: 1, deadline: context.deadline)
        await gate.complete(1, records: [])
        try await context.settle(history)
        history.panelOpened()
        try await gate.wait(for: 2, deadline: context.deadline)
        history.panelOpened()
        XCTAssertNil(history.refresh())
        history.panelClosed()
        await gate.complete(2, records: [])
        try await context.settle(history)
        try await Task.sleep(for: policy.visibleInterval * 2)
        let count = await gate.count
        XCTAssertEqual(count, 2)
        history.panelOpened()
        try await gate.wait(for: 3, deadline: context.deadline)
        history.panelClosed()
        await gate.complete(3, records: [])
        try await context.settle(history)
    }

    func testWakeCannotBeSatisfiedByCalendarProjection() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        let counter = CountingLocalRead()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, limits in
            try await counter.read(roots, limits: limits)
        }
        let history = context.coordinator(reader: reader)
        await history.add(fixture.url, kind: .openCode)?.value
        context.now = try LocalUsageFixtures.date("2026-12-17T00:00:00Z")
        let projection = try XCTUnwrap(history.calendarChanged())
        let wake = history.didWake()
        await projection.value
        await wake?.value
        let count = await counter.count
        XCTAssertEqual(count, 2)
        XCTAssertFalse(history.isRefreshing)
    }
    func testCalendarChangeDuringCancelledOrDeniedSelectionRestoresCachedProjection() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        for error in [CocoaError.Code.userCancelled, .fileReadNoPermission] {
            try await self.checkCalendarDuringFailedSelection(error)
        }
    }

    private func checkCalendarDuringFailedSelection(_ error: CocoaError.Code) async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, _ in
            try await gate.read(from: roots)
        }
        let history = context.coordinator(reader: reader)
        defer {
            history.panelClosed()
            context.removeSources(history, kind: .openCode)
            Task { await gate.finish() }
        }
        history.add(fixture.url, kind: .openCode)
        try await gate.wait(for: 1, deadline: context.deadline)
        await gate.complete(
            1,
            records: [try LocalRecordFixture(id: "old", date: context.now).record()]
        )
        try await context.settle(history)
        let consent = history.prepare(kind: .openCode) {
            _ = await gate.read()
            throw CocoaError(error)
        }
        try await gate.wait(for: 2, deadline: context.deadline)
        context.calendar = try LocalUsageFixtures.calendar(timeZone: "Pacific/Honolulu")
        history.calendarChanged()
        context.calendar = try LocalUsageFixtures.calendar()
        if error != .userCancelled {
            context.now = try LocalUsageFixtures.date("2026-12-17T00:00:00Z")
        }
        history.panelOpened()
        XCTAssertEqual(
            history.snapshot.presentationHeaderPhrases.map(\.text),
            ["Loading local history…"]
        )
        await gate.complete(2, records: [])
        await consent?.value
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, error == .userCancelled ? 120 : 0)
        XCTAssertEqual(history.snapshot.periods.sevenDays.tokens, 120)
        XCTAssertEqual(
            history.snapshot.headerPhrases.contains { $0.id == "today-sessions" },
            error == .userCancelled
        )
        let count = await gate.count
        XCTAssertEqual(count, 2)
    }
}
