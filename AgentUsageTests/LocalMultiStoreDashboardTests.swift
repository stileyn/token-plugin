import Foundation
import XCTest

@MainActor
final class LocalMultiStoreDashboardTests: XCTestCase {
    private func database(_ replies: [String]) throws -> SQLiteUsageFixture {
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        for (index, id) in replies.enumerated() {
            try fixture.assistant(id: id, session: "root", sequence: index)
        }
        return fixture
    }

    func testCombinedDashboardDeduplicatesCopiesAndRestoresPerStoreConsent() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let direct = try self.database(["a", "b"])
        let managed = try self.database(["a", "b", "c"])
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        defer { context.removeSources(history, kind: .openCode) }
        await history.add(direct.url, kind: .openCode)?.value
        await history.add(managed.url, kind: .openCode)?.value
        let model = DashboardModel(history: history, quota: nil)
        for period in UsagePeriod.allCases {
            let usage = model.snapshot.periods.snapshot(for: period)
            XCTAssertEqual(usage.tokens, 360)
            XCTAssertEqual(usage.requests, 3)
            XCTAssertEqual(usage.rows.reduce(0) { $0 + $1.tokens }, 360)
            XCTAssertEqual(usage.providers.reduce(0) { $0 + $1.tokens }, 360)
            XCTAssertTrue(usage.requestsAvailable)
        }
        XCTAssertEqual(model.snapshot.headerPhrases.last?.text, "1 session today")
        let stores = history.selectedStores(.openCode)
        XCTAssertEqual(stores.count, 2)
        let key = try context.firstKey(history, kind: .openCode)
        await history.setEnabled(false, key: key)?.value
        let saved = context.defaults.data(forKey: LocalHistorySource.openCode.preferenceKey)
        let restored = context.coordinator(reader: reader)
        defer { context.removeSources(restored, kind: .openCode) }
        XCTAssertEqual(restored.selectedStores(.openCode).map(\.id), stores.map(\.id))
        XCTAssertEqual(restored.selectedStores(.openCode).map(\.isEnabled), [false, true])
        await restored.refresh()?.value
        XCTAssertEqual(restored.snapshot.periods.today.tokens, 360)
        XCTAssertEqual(
            context.defaults.data(forKey: LocalHistorySource.openCode.preferenceKey),
            saved
        )
        await restored.remove(key: key)?.value
        XCTAssertEqual(restored.selectedStores(.openCode).map(\.id), [stores[1].id])
        XCTAssertEqual(restored.snapshot.periods.today.tokens, 360)
        XCTAssertTrue(FileManager.default.fileExists(atPath: direct.url.path))
    }

    func testFailedStoreKeepsCurrentPeerAndItsOwnSeparateStaleContribution() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let direct = try self.database(["a"])
        let managed = try self.database(["b"])
        let history = context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        defer { context.removeSources(history, kind: .openCode) }
        await history.add(direct.url, kind: .openCode)?.value
        await history.add(managed.url, kind: .openCode)?.value
        let store = try XCTUnwrap(history.selectedStores(.openCode).last)
        let failedKey = LocalHistoryStoreKey(kind: .openCode, id: store.id)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 240)
        let lastGood = context.now
        context.now = context.now.addingTimeInterval(600)
        try Data("invalid synthetic SQLite".utf8).write(to: managed.url)
        await history.refresh()?.value
        let usage = history.snapshot.periods.today
        XCTAssertEqual(usage.tokens, 120)
        XCTAssertTrue(usage.isLowerBound)
        XCTAssertFalse(usage.requestsAvailable)
        XCTAssertEqual(history.storeIssues[failedKey], "OpenCode store 2 history unavailable")
        XCTAssertEqual(history.sourceSummaries[failedKey]?.tokens, 120)
        XCTAssertEqual(history.sourceSummaries[failedKey]?.lastSuccessfulAt, lastGood)
        XCTAssertEqual(history.sourceSummaries[failedKey]?.isStale, true)
        await history.setEnabled(false, key: failedKey)?.value
        XCTAssertNil(history.sourceSummaries[failedKey])
        XCTAssertNil(history.storeIssues[failedKey])
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(history.snapshot.periods.today.requestsAvailable)
        await history.remove(key: failedKey)?.value
        XCTAssertEqual(history.selectedStores(.openCode).count, 1)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
    }

    func testLateCombinedReadCannotReviveDisabledStoreOrDiscardEnabledPeer() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let direct = try self.database([])
        let managed = try self.database([])
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, _ in
            try await gate.read(from: roots)
        }
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .openCode)
            Task { await gate.finish() }
        }
        let firstRecord = try LocalRecordFixture(id: "a", date: context.now).record()
        let nextRecord = try LocalRecordFixture(id: "b", date: context.now, tokens: 240).record()
        history.add(direct.url, kind: .openCode)
        try await gate.wait(for: 1, deadline: context.deadline)
        await gate.complete(1, records: [firstRecord])
        try await context.settle(history)
        let directKey = try context.firstKey(history, kind: .openCode)
        let obsolete = try XCTUnwrap(history.add(managed.url, kind: .openCode))
        try await gate.wait(for: 2, deadline: context.deadline)
        let current = try XCTUnwrap(history.setEnabled(false, key: directKey))
        try await gate.wait(for: 3, deadline: context.deadline)
        await gate.complete(3, records: [nextRecord])
        await current.value
        await gate.complete(2, records: [firstRecord, nextRecord])
        await obsolete.value
        XCTAssertEqual(history.selectedStores(.openCode).map(\.isEnabled), [false, true])
        XCTAssertEqual(history.snapshot.periods.today.tokens, 240)
        XCTAssertEqual(history.snapshot.periods.today.requests, 1)
        XCTAssertNil(history.sourceSummaries[directKey])
    }

    func testFailedAdditionDuringFirstReadResumesSavedStoreWithoutPhantomLoading() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let direct = try self.database([])
        let gate = LocalReadGate()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, _ in
            try await gate.read(from: roots)
        }
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .openCode)
            Task { await gate.finish() }
        }
        let obsolete = try XCTUnwrap(history.add(direct.url, kind: .openCode))
        try await gate.wait(for: 1, deadline: context.deadline)
        let saved = history.selectedStores(.openCode)
        let invalid = try XCTUnwrap(URL(string: "https://example.invalid/history.sqlite"))
        await history.add(invalid, kind: .openCode)?.value
        XCTAssertEqual(history.selectedStores(.openCode), saved)
        XCTAssertTrue(
            history.isRefreshing,
            "The saved store must resume its interrupted first read"
        )
        guard history.isRefreshing else {
            return
        }
        try await gate.wait(for: 2, deadline: context.deadline)
        let record = try LocalRecordFixture(id: "current", date: context.now).record()
        await gate.complete(2, records: [record])
        try await context.settle(history)
        await gate.complete(1, records: [])
        await obsolete.value
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(history.snapshot.periods.today.requestsAvailable)
        XCTAssertFalse(history.isRefreshing)
    }

    func testFailedRootLabelsKeepSavedOrderAcrossDisabledAndUnresolvableStores() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        for kind in LocalHistorySource.allCases {
            let first = try CodexHistoryFixture()
            let second = try CodexHistoryFixture()
            let firstURL =
                kind == .openCode ? try first.write(Data(), path: "a.sqlite") : first.root
            let secondURL =
                kind == .openCode ? try second.write(Data(), path: "b.sqlite") : second.root
            let disabled = try await reader.prepare(firstURL, kind: kind, stores: [])
            let failure = try await reader.prepare(secondURL, kind: kind, stores: [])
            let stores = [
                LocalHistoryStore(id: disabled.id, bookmark: disabled.bookmark, isEnabled: false),
                failure,
                LocalHistoryStore(id: UUID(), bookmark: Data([1]), isEnabled: true),
            ]
            let list = try LocalSourceList(stores: stores, isLegacy: false)
            let batch = try await reader.readSources([kind: list], cached: nil, gaps: [])
            let secondKey = LocalHistoryStoreKey(kind: kind, id: failure.id)
            XCTAssertEqual(batch.failed[secondKey], "\(kind.rawValue) store 2 history unavailable")
            XCTAssertEqual(
                batch.history.issues,
                [
                    "\(kind.rawValue) store 2 history unavailable",
                    "\(kind.rawValue) store 3 history unavailable",
                ]
            )
            XCTAssertEqual(batch.failed.count, 2)
            XCTAssertTrue(batch.history.records.isEmpty)
            let unresolved = LocalHistoryStore(
                id: disabled.id,
                bookmark: Data([2]),
                isEnabled: true
            )
            let missingFirst = try LocalSourceList(stores: [unresolved, failure], isLegacy: false)
            let other = try await reader.readSources([kind: missingFirst], cached: nil, gaps: [])
            XCTAssertEqual(other.failed.count, 2)
            XCTAssertEqual(
                other.history.issues,
                [
                    "\(kind.rawValue) store 1 history unavailable",
                    "\(kind.rawValue) store 2 history unavailable",
                ]
            )
        }
    }
}
