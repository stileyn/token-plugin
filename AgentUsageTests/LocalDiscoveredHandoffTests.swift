import Foundation
import XCTest

private final class DiscoveryPreparationGate: @unchecked Sendable {
    private static let firstPostBookmarkValidation = 3
    private let condition = NSCondition()
    private let deadline: Date
    private var calls = 0
    private var blocked = false
    private var released = false

    var isBlocked: Bool {
        self.condition.lock()
        defer { self.condition.unlock() }
        return self.blocked
    }

    init(timeout: TimeInterval) {
        self.deadline = Date().addingTimeInterval(timeout)
    }

    func check() throws -> Bool {
        self.condition.lock()
        defer { self.condition.unlock() }
        self.calls += 1
        if self.calls == Self.firstPostBookmarkValidation {
            self.blocked = true
            while !self.released {
                guard self.condition.wait(until: self.deadline) else {
                    throw LocalHistoryTestSetupError.timeout
                }
            }
        }
        return true
    }

    func release() {
        self.condition.lock()
        defer { self.condition.unlock() }
        self.released = true
        self.condition.broadcast()
    }
}

@MainActor
final class LocalDiscoveredHandoffTests: XCTestCase {
    private func candidate(_ fixture: CodexHistoryFixture) async throws -> LocalDiscoveryCandidate {
        _ = try fixture.write(Data(), path: "home/.local/share/opencode/opencode.db")
        let locations = LocalDiscoveryLocations(
            home: fixture.root.appendingPathComponent("home"),
            applicationSupport: fixture.root.appendingPathComponent("support")
        )
        let discovery = LocalSourceDiscovery()
        let result = try await discovery.find(in: locations, approved: [], limits: .standard)
        return try XCTUnwrap(result.candidates.first)
    }

    func testFailedValidationPreservesSelectionTotalsAndSummary() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let old = try SQLiteUsageFixture()
        let replacement = try CodexHistoryFixture()
        let candidate = try await self.candidate(replacement)
        let record = try LocalRecordFixture(id: "old", date: context.now).record()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try LocalUsageFixtures.storeRead([record], roots: urls, issues: [])
        }
        let history = context.coordinator(reader: reader)
        await history.add(old.url, kind: .openCode)?.value
        let selected = history.selectedStores(.openCode).first
        let summary = context.summary(history, kind: .openCode)
        try FileManager.default.moveItem(
            at: candidate.url,
            to: candidate.url.appendingPathExtension("old")
        )
        try Data().write(to: candidate.url)
        await history.use(candidate, discovery: LocalSourceDiscovery())?.value
        XCTAssertEqual(history.selectedStores(.openCode).first, selected)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertEqual(context.summary(history, kind: .openCode)?.tokens, summary?.tokens)
        XCTAssertEqual(context.summary(history, kind: .openCode)?.isStale, false)
        XCTAssertEqual(history.status, LocalDiscoveryIssue.changed.rawValue)
        XCTAssertNotNil(history.calendarChanged())
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
    }

    func testSuccessfulHandoffHidesOldSnapshotUntilNewReadCompletes() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let old = try SQLiteUsageFixture()
        let replacement = try CodexHistoryFixture()
        let candidate = try await self.candidate(replacement)
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try await gate.read(from: urls)
        }
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .openCode)
            Task { await gate.finish() }
        }
        history.add(old.url, kind: .openCode)
        try await gate.wait(for: 1, deadline: context.deadline)
        let record = try LocalRecordFixture(id: "old", date: context.now).record()
        await gate.complete(1, records: [record])
        try await context.settle(history)
        let selected = history.selectedStores(.openCode).first
        let pending = try XCTUnwrap(history.use(candidate, discovery: LocalSourceDiscovery()))
        try await gate.wait(for: 2, deadline: context.deadline)
        XCTAssertEqual(history.selectedStores(.openCode).first, selected)
        XCTAssertEqual(history.selectedStores(.openCode).count, 2)
        XCTAssertTrue(history.isRefreshing)
        for period in history.snapshot.periods.all {
            XCTAssertFalse(period.tokensAvailable)
            XCTAssertFalse(period.requestsAvailable)
            XCTAssertEqual(period.status, .loading)
            XCTAssertTrue(period.rows.isEmpty)
        }
        XCTAssertEqual(context.summary(history, kind: .openCode)?.tokens, 120)
        let next = try LocalRecordFixture(id: "new", date: context.now, tokens: 240).record()
        await gate.complete(2, records: [next])
        await pending.value
        XCTAssertEqual(history.snapshot.periods.today.tokens, 240)
        XCTAssertEqual(context.summary(history, kind: .openCode)?.tokens, 240)
    }

    func testLatePreparedCandidateCannotReviveRemovedOrDisabledSelection() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        for remove in [false, true] {
            let context = try LocalHistoryTestContext()
            defer { context.clean() }
            let old = try SQLiteUsageFixture()
            let replacement = try CodexHistoryFixture()
            let candidate = try await self.candidate(replacement)
            let gate = DiscoveryPreparationGate(timeout: LocalHistoryTestContext.timeoutSeconds)
            defer { gate.release() }
            let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
                try LocalUsageFixtures.storeRead([], roots: urls, issues: [])
            }
            let history = context.coordinator(reader: reader)
            await history.add(old.url, kind: .openCode)?.value
            let bookmark = history.selectedStores(.openCode).first?.bookmark
            let discovery = LocalSourceDiscovery { _ in try gate.check() }
            let pending = try XCTUnwrap(history.use(candidate, discovery: discovery))
            while !gate.isBlocked {
                guard ContinuousClock.now < context.deadline else {
                    throw LocalHistoryTestSetupError.timeout
                }
                try await Task.sleep(for: .milliseconds(1))
            }
            if remove {
                context.removeSources(history, kind: .openCode)
            } else {
                history.setEnabled(false, key: try context.firstKey(history, kind: .openCode))
            }
            gate.release()
            await pending.value
            XCTAssertTrue(history.snapshot.periods.allUnavailable)
            XCTAssertFalse(history.isRefreshing)
            if remove {
                XCTAssertNil(history.selectedStores(.openCode).first)
            } else {
                XCTAssertEqual(history.selectedStores(.openCode).first?.bookmark, bookmark)
                XCTAssertEqual(history.selectedStores(.openCode).first?.isEnabled, false)
            }
        }
    }
}
