import Foundation
import XCTest

actor LocalReadGate {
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

    func read(from roots: [URL]) async throws -> LocalStoreReadResult {
        let snapshot = await self.read()
        return try LocalUsageFixtures.storeRead(
            snapshot.records,
            roots: roots,
            issues: Set(snapshot.issues.map(\.rawValue))
        )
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
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try await gate.read(from: urls)
        }
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .openCode)
            Task { await gate.finish() }
        }
        let firstRecord = try LocalRecordFixture(id: "first", date: context.now).record()
        let nextRecord = try LocalRecordFixture(id: "second", date: context.now, tokens: 240)
            .record()
        history.add(first.url, kind: .openCode)
        try await gate.wait(for: 1, deadline: context.deadline)
        await gate.complete(1, records: [firstRecord])
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        let firstKey = try context.firstKey(history, kind: .openCode)
        let interrupted = try XCTUnwrap(history.refresh())
        try await gate.wait(for: 2, deadline: context.deadline)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(history.isRefreshing)
        XCTAssertNil(history.refresh())
        history.setEnabled(false, key: firstKey)
        await gate.complete(2, records: [nextRecord])
        await interrupted.value
        XCTAssertEqual(history.selectedStores(.openCode).first?.isEnabled, false)
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
        let obsolete = try XCTUnwrap(history.setEnabled(true, key: firstKey))
        try await gate.wait(for: 3, deadline: context.deadline)
        let replacement = try XCTUnwrap(history.add(second.url, kind: .openCode))
        try await gate.wait(for: 4, deadline: context.deadline)
        XCTAssertFalse(history.snapshot.periods.today.tokensAvailable)
        await gate.complete(4, records: [nextRecord])
        await replacement.value
        await gate.complete(3, records: [firstRecord])
        await obsolete.value
        XCTAssertEqual(history.selectedStores(.openCode).first?.id, firstKey.id)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 240)
        context.removeSources(history, kind: .openCode)
        XCTAssertNil(history.selectedStores(.openCode).first)
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
        XCTAssertNil(history.refresh())
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.url.path))
    }

    func testLateCodexCompletionCannotReviveDisabledOrRemovedSource() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let database = try SQLiteUsageFixture()
        try database.schema(legacy: false, current: true)
        try database.assistant(id: "peer", session: "root", sequence: 0)
        let home = try CodexHistoryFixture()
        let gate = LocalReadGate()
        let openCode = OpenCodeUsageReader()
        let reader = LocalHistoryReader(
            limits: SQLiteUsageFixture.limits,
            codexLimits: .standard,
            readRecords: { urls, limits in try await openCode.read(from: urls, limits: limits) },
            readCodexRecords: { urls, _ in
                try await gate.read(from: urls)
            }
        )
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .codex)
            context.removeSources(history, kind: .openCode)
            Task { await gate.finish() }
        }
        history.add(database.url, kind: .openCode)
        try await context.settle(history)
        let lateRecord = try LocalRecordFixture(
            id: "late",
            date: context.now,
            client: .codex
        ).record()
        let pending = try XCTUnwrap(history.add(home.root, kind: .codex))
        try await gate.wait(for: 1, deadline: context.deadline)
        history.setEnabled(false, key: try context.firstKey(history, kind: .codex))
        await gate.complete(1, records: [lateRecord])
        await pending.value
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertEqual(history.selectedStores(.openCode).first?.isEnabled, true)
        XCTAssertEqual(history.selectedStores(.codex).first?.isEnabled, false)
        let removed = try XCTUnwrap(
            history.setEnabled(true, key: try context.firstKey(history, kind: .codex))
        )
        try await gate.wait(for: 2, deadline: context.deadline)
        context.removeSources(history, kind: .codex)
        await gate.complete(2, records: [lateRecord])
        await removed.value
        try await context.settle(history)
        XCTAssertNil(history.selectedStores(.codex).first)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(history.snapshot.periods.today.requestsAvailable)
    }

    func testCalendarChangesUseCachedRecordsAndCompletionDate() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try await gate.read(from: urls)
        }
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .openCode)
            Task { await gate.finish() }
        }
        let record = try LocalRecordFixture(
            id: "reply",
            date: LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        ).record()
        history.add(fixture.url, kind: .openCode)
        try await gate.wait(for: 1, deadline: context.deadline)
        await gate.complete(1, records: [record])
        try await context.settle(history)
        let visible = history.snapshot.headerPhrases
        let refresh = history.refresh()
        try await gate.wait(for: 2, deadline: context.deadline)
        XCTAssertEqual(history.snapshot.headerPhrases, visible)
        context.now = try LocalUsageFixtures.date("2026-12-17T00:00:00Z")
        XCTAssertNil(history.calendarChanged())
        XCTAssertEqual(
            history.snapshot.presentationHeaderPhrases.map(\.text),
            ["Loading local history…"]
        )
        await gate.complete(2, records: [record])
        await refresh?.value
        XCTAssertFalse(history.snapshot.headerPhrases.contains { $0.id == "today-tokens" })
        XCTAssertEqual(history.snapshot.periods.today.requests, 0)
        XCTAssertEqual(history.snapshot.periods.sevenDays.requests, 1)
        context.calendar = try LocalUsageFixtures.calendar(timeZone: "Pacific/Honolulu")
        history.calendarChanged()
        XCTAssertEqual(
            history.snapshot.presentationHeaderPhrases.map(\.text),
            ["Loading local history…"]
        )
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.requests, 1)
        let completedReadCount = await gate.count
        XCTAssertEqual(completedReadCount, 2)
        history.setEnabled(false, key: try context.firstKey(history, kind: .openCode))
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
            id: "reply",
            date: LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        ).record()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try LocalUsageFixtures.storeRead([record], roots: urls, issues: [])
        }
        let before = context.now
        let after = try LocalUsageFixtures.date("2026-12-17T00:00:00Z")
        var clockReads = 0
        let history = LocalHistoryCoordinator(
            preferences: LocalSourcePreferences(defaults: context.defaults),
            reader: reader,
            policy: .standard,
            now: {
                clockReads += 1
                return clockReads == 1 ? before : after
            },
            calendar: { context.calendar }
        )
        defer { context.removeSources(history, kind: .openCode) }
        let operation = try XCTUnwrap(history.add(fixture.url, kind: .openCode))
        XCTAssertEqual(clockReads, 0)
        await operation.value
        XCTAssertEqual(history.snapshot.periods.today.requests, 0)
        XCTAssertEqual(history.snapshot.periods.sevenDays.requests, 1)
        XCTAssertEqual(clockReads, 4)
    }
    func testDisablingKimiDuringPeerReadRejectsObsoleteCombinedGeneration() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let peer = try SQLiteUsageFixture()
        let kimi = try CodexHistoryFixture()
        _ = try kimi.write(
            Data("{\"id\":\"root\",\"version\":2,\"createdAt\":1000}".utf8),
            path: "sessions/work/root/state.json"
        )
        let usage = """
            {"type":"usage.record","agentId":"main","model":"alias","time":1797415200000,
            "usage":{"inputOther":100,"output":20,"inputCacheRead":0,"inputCacheCreation":0}}
            """.replacingOccurrences(of: "\n", with: "")
        let header = "{\"type\":\"metadata\",\"protocol_version\":\"1.5\",\"created_at\":1000}"
        let wire = Data((header + "\n" + usage).utf8)
        _ = try kimi.write(wire, path: "sessions/work/root/agents/main/wire.jsonl")
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try await gate.read(from: urls)
        }
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .kimiCode)
            context.removeSources(history, kind: .openCode)
            Task { await gate.finish() }
        }
        history.add(kimi.root, kind: .kimiCode)
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        let obsolete = try XCTUnwrap(history.add(peer.url, kind: .openCode))
        try await gate.wait(for: 1, deadline: context.deadline)
        let current = try XCTUnwrap(
            history.setEnabled(false, key: try context.firstKey(history, kind: .kimiCode))
        )
        try await gate.wait(for: 2, deadline: context.deadline)
        let date = try LocalUsageFixtures.date("2026-12-16T10:00:00Z")
        let record = try LocalRecordFixture(id: "peer", date: date).record()
        await gate.complete(2, records: [record])
        await current.value
        await gate.complete(1, records: [record])
        await obsolete.value
        XCTAssertEqual(history.selectedStores(.kimiCode).first?.isEnabled, false)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertNil(context.summary(history, kind: .kimiCode))
    }
}
