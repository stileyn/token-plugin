import Foundation
import XCTest

private actor RecoveryReadCounter {
    private(set) var count = 0

    func increment() -> Int {
        self.count += 1
        return self.count
    }
}

@MainActor
final class LocalSourceRecoveryTests: XCTestCase {
    func testExplicitResetRecoversOnlyBlockedClientPreferences() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let valid = try LocalSourceList(
            stores: [
                LocalHistoryStore(id: UUID(), bookmark: Data([1, 2, 3]), isEnabled: true)
            ],
            isLegacy: false
        )
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        try preferences.saveList(valid, source: .openCode)
        let corrupt = Data("not a saved source list".utf8)
        let codexKey = LocalHistorySource.codex.preferenceKey
        context.defaults.set(corrupt, forKey: codexKey)
        context.defaults.set("preserved", forKey: "unrelated")
        let fixture = try SQLiteUsageFixture()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        XCTAssertNotNil(history.blockedSources[.codex])
        XCTAssertEqual(history.selectedStores(.openCode), valid.stores)
        XCTAssertFalse(history.resetBlockedSource(.openCode))
        XCTAssertEqual(context.defaults.data(forKey: codexKey), corrupt)

        XCTAssertTrue(history.resetBlockedSource(.codex))
        XCTAssertNil(history.blockedSources[.codex])
        XCTAssertTrue(history.selectedStores(.codex).isEmpty)
        XCTAssertNil(context.defaults.object(forKey: codexKey))
        XCTAssertEqual(
            try preferences.loadList(source: .openCode),
            valid
        )
        XCTAssertEqual(context.defaults.string(forKey: "unrelated"), "preserved")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.url.path))
        XCTAssertFalse(history.resetBlockedSource(.codex))
    }

    func testResettingOnlyBlockedSourceReturnsToSetupState() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let invalid = Data("invalid".utf8)
        let key = LocalHistorySource.openCode.preferenceKey
        context.defaults.set(invalid, forKey: key)
        let history = context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        XCTAssertEqual(history.status, "Saved OpenCode source settings could not be decoded")
        XCTAssertTrue(history.resetBlockedSource(.openCode))
        XCTAssertEqual(history.status, LocalHistoryCoordinator.setupMessage)
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
    }

    func testPreferencesResetRemovesOnlyThatClientKey() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        context.defaults.set("preserved", forKey: "unrelated")
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        let bytes = Data("blocked synthetic value".utf8)
        context.defaults.set(bytes, forKey: LocalHistorySource.kimiCode.preferenceKey)
        preferences.resetSource(.kimiCode)
        XCTAssertNil(context.defaults.object(forKey: LocalHistorySource.kimiCode.preferenceKey))
        XCTAssertEqual(context.defaults.string(forKey: "unrelated"), "preserved")
        let empty = try LocalSourceList(stores: [], isLegacy: false)
        XCTAssertNoThrow(try preferences.saveList(empty, source: .kimiCode))
    }

    func testResetBlockedSourceReconcilesLoadedSnapshotWithoutNewRead() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "reply", session: "root", sequence: 0)
        let codexKey = LocalHistorySource.codex.preferenceKey
        context.defaults.set(Data("corrupt".utf8), forKey: codexKey)
        let counting = CountingLocalRead()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, limits in
            try await counting.read(urls, limits: limits)
        }
        let history = context.coordinator(reader: reader)
        defer { context.removeSources(history, kind: .openCode) }
        await history.add(fixture.url, kind: .openCode)?.value
        try await context.settle(history)
        let issue = try XCTUnwrap(history.blockedSources[.codex])
        XCTAssertTrue(history.status.contains(issue))
        XCTAssertEqual(history.snapshot.periods.today.status, .partial)
        XCTAssertTrue(history.snapshot.periods.today.isLowerBound)
        XCTAssertFalse(history.snapshot.periods.today.requestsAvailable)
        XCTAssertFalse(history.snapshot.headerPhrases.contains { $0.id == "today-tokens" })
        let reads = await counting.count
        let lastRead = history.freshness.lastRead

        XCTAssertTrue(history.resetBlockedSource(.codex))
        try await context.settle(history)
        let afterResetReads = await counting.count
        XCTAssertEqual(afterResetReads, reads)
        XCTAssertEqual(history.freshness.lastRead, lastRead)
        XCTAssertNil(history.blockedSources[.codex])
        XCTAssertNil(context.defaults.object(forKey: codexKey))
        XCTAssertFalse(history.status.contains(issue))
        XCTAssertEqual(history.status, "Local history is on.")
        XCTAssertEqual(history.snapshot.periods.today.status, .complete)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertEqual(history.snapshot.periods.today.requests, 1)
        XCTAssertFalse(history.snapshot.periods.today.isLowerBound)
        XCTAssertTrue(history.snapshot.periods.today.requestsAvailable)
        XCTAssertTrue(history.snapshot.headerPhrases.contains { $0.id == "today-tokens" })
        XCTAssertTrue(history.snapshot.headerPhrases.contains { $0.id == "today-sessions" })
    }

    func testResetBlockedSourceDuringReadNeverReauthorizesOrKeepsStaleGap() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try await gate.read(from: urls)
        }
        let codexKey = LocalHistorySource.codex.preferenceKey
        context.defaults.set(Data("corrupt".utf8), forKey: codexKey)
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .openCode)
            Task { await gate.finish() }
        }
        let task = try XCTUnwrap(history.add(fixture.url, kind: .openCode))
        try await gate.wait(for: 1, deadline: context.deadline)
        let issue = try XCTUnwrap(history.blockedSources[.codex])

        XCTAssertTrue(history.resetBlockedSource(.codex))
        XCTAssertNil(history.blockedSources[.codex])
        XCTAssertTrue(history.selectedStores(.codex).isEmpty)
        XCTAssertNil(context.defaults.object(forKey: codexKey))
        let record = try LocalRecordFixture(id: "peer", date: context.now).record()
        await gate.complete(1, records: [record])
        await task.value
        try await context.settle(history)
        let reads = await gate.count
        XCTAssertEqual(reads, 1)
        XCTAssertFalse(history.status.contains(issue))
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertFalse(history.snapshot.periods.today.isLowerBound)
        XCTAssertTrue(history.snapshot.periods.today.requestsAvailable)
        XCTAssertTrue(history.snapshot.headerPhrases.contains { $0.id == "today-tokens" })
        XCTAssertNotNil(history.freshness.lastRead)
    }

    func testResetBlockedSourceKeepsGenuinePeerGap() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        context.defaults.set(
            Data("corrupt".utf8),
            forKey: LocalHistorySource.codex.preferenceKey
        )
        let record = try LocalRecordFixture(id: "peer", date: context.now).record()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try LocalUsageFixtures.storeRead(
                [record],
                roots: urls,
                issues: ["OpenCode fixture gap"]
            )
        }
        let history = context.coordinator(reader: reader)
        defer { context.removeSources(history, kind: .openCode) }
        await history.add(fixture.url, kind: .openCode)?.value
        try await context.settle(history)
        let issue = try XCTUnwrap(history.blockedSources[.codex])
        XCTAssertTrue(history.status.contains(issue))
        XCTAssertTrue(history.status.contains("OpenCode fixture gap"))

        XCTAssertTrue(history.resetBlockedSource(.codex))
        try await context.settle(history)
        XCTAssertFalse(history.status.contains(issue))
        XCTAssertTrue(history.status.contains("OpenCode fixture gap"))
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertEqual(history.snapshot.periods.today.status, .partial)
        XCTAssertTrue(history.snapshot.periods.today.isLowerBound)
        XCTAssertEqual(
            history.snapshot.periods.today.unavailableSources,
            ["OpenCode fixture gap"]
        )
        XCTAssertFalse(history.snapshot.headerPhrases.contains { $0.id == "today-tokens" })
    }

    func testResetBlockedSourceWhileRemainingPeerUnavailable() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let codexKey = LocalHistorySource.codex.preferenceKey
        context.defaults.set(Data("corrupt".utf8), forKey: codexKey)
        let reads = RecoveryReadCounter()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { _, _ in
            _ = await reads.increment()
            throw LocalDiscoveryIssue.unavailable
        }
        let history = context.coordinator(reader: reader)
        defer { context.removeSources(history, kind: .openCode) }
        await history.add(fixture.url, kind: .openCode)?.value
        try await context.settle(history)
        let issue = try XCTUnwrap(history.blockedSources[.codex])
        XCTAssertTrue(history.status.contains(issue))
        XCTAssertTrue(history.status.contains("OpenCode history unavailable"))
        let readsBeforeReset = await reads.count
        XCTAssertEqual(readsBeforeReset, 1)

        XCTAssertTrue(history.resetBlockedSource(.codex))
        try await context.settle(history)
        let readsAfterReset = await reads.count
        XCTAssertEqual(readsAfterReset, readsBeforeReset)
        XCTAssertNil(history.blockedSources[.codex])
        XCTAssertNil(context.defaults.object(forKey: codexKey))
        XCTAssertEqual(history.selectedStores(.openCode).count, 1)
        XCTAssertEqual(history.status, "OpenCode history unavailable")
        XCTAssertFalse(history.status.contains(issue))
        XCTAssertEqual(history.snapshot.periods.today.status, .unavailable)
        XCTAssertEqual(
            history.snapshot.periods.today.unavailableSources,
            ["OpenCode history unavailable"]
        )
        XCTAssertFalse(history.snapshot.periods.today.tokensAvailable)
        XCTAssertFalse(history.snapshot.periods.today.requestsAvailable)
        XCTAssertEqual(history.snapshot.periods.today.displayedTokens, "—")
        XCTAssertFalse(history.snapshot.headerPhrases.contains { $0.text.contains(issue) })
        XCTAssertTrue(
            history.snapshot.headerPhrases.contains { phrase in
                phrase.text.contains("OpenCode history unavailable")
            }
        )
    }
}
