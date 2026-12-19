import Foundation
import XCTest

@MainActor
final class LocalMultiStoreConsentTests: XCTestCase {
    func testAddingDisabledHardLinkPreservesIDAndDoesNotEnableReads() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "a", session: "root", sequence: 0)
        let alias = fixture.directory.appendingPathComponent("alias.sqlite")
        try FileManager.default.linkItem(at: fixture.url, to: alias)
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        defer { context.removeSources(history, kind: .openCode) }
        await history.add(fixture.url, kind: .openCode)?.value
        let key = try context.firstKey(history, kind: .openCode)
        await history.setEnabled(false, key: key)?.value
        await history.add(alias, kind: .openCode)?.value
        XCTAssertEqual(history.selectedStores(.openCode).map(\.id), [key.id])
        XCTAssertEqual(history.selectedStores(.openCode).map(\.isEnabled), [false])
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
        XCTAssertNil(history.refresh())
        await history.setEnabled(true, key: key)?.value
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertEqual(history.snapshot.periods.today.requests, 1)
    }

    func testPersistedAliasesUseOneNativeReadAndConflictingConsentStaysOff() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "a", session: "root", sequence: 0)
        let alias = fixture.directory.appendingPathComponent("alias.sqlite")
        try FileManager.default.linkItem(at: fixture.url, to: alias)
        let counting = CountingLocalRead()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { roots, limits in
            try await counting.read(roots, limits: limits)
        }
        let first = try await reader.prepare(fixture.url, kind: .openCode, stores: [])
        let second = try await reader.prepare(alias, kind: .openCode, stores: [])
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        try preferences.saveList(
            LocalSourceList(stores: [first, second], isLegacy: false),
            source: .openCode
        )
        let history = context.coordinator(reader: reader)
        defer { context.removeSources(history, kind: .openCode) }
        await history.refresh()?.value
        let counts = await counting.rootCounts
        XCTAssertEqual(counts, [1])
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        let disabled = LocalHistoryStoreKey(kind: .openCode, id: second.id)
        await history.setEnabled(false, key: disabled)?.value
        let afterConflict = await counting.rootCounts
        XCTAssertEqual(afterConflict, [1])
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
        let enabled = LocalHistoryStoreKey(kind: .openCode, id: first.id)
        XCTAssertEqual(history.storeIssues[enabled], "OpenCode alias consent conflicts")
        await history.remove(key: disabled)?.value
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(history.snapshot.periods.today.requestsAvailable)
    }

    func testUnknownAndMixedConsentCannotReadOrOverwriteButDoNotBlockPeer() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        try fixture.schema(legacy: false, current: true)
        try fixture.assistant(id: "a", session: "root", sequence: 0)
        let home = try CodexHistoryFixture()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let key = LocalHistorySource.codex.preferenceKey
        let candidate = try LocalDiscoveryCandidate(
            id: LocalDiscoveryMetadata().identity(home.root, source: .codex),
            url: home.root,
            aliases: [],
            allowedTargets: [home.root.path]
        )
        let values: [Any] = [
            Data("{\"version\":2,\"stores\":[]}".utf8),
            Data("{\"version\":1,\"stores\":[],\"bookmark\":\"AQ==\",\"isEnabled\":true}".utf8),
            "unknown settings",
        ]
        for value in values {
            context.defaults.set(value, forKey: key)
            let saved = context.defaults.object(forKey: key) as? NSObject
            let history = context.coordinator(reader: reader)
            defer { context.removeSources(history, kind: .openCode) }
            XCTAssertNotNil(history.blockedSources[.codex])
            XCTAssertTrue(history.selectedStores(.codex).isEmpty)
            XCTAssertNil(history.add(home.root, kind: .codex))
            XCTAssertNil(history.use(candidate, discovery: LocalSourceDiscovery()))
            await history.add(fixture.url, kind: .openCode)?.value
            XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
            XCTAssertTrue(history.snapshot.periods.today.isLowerBound)
            XCTAssertFalse(history.snapshot.periods.today.requestsAvailable)
            XCTAssertEqual(context.defaults.object(forKey: key) as? NSObject, saved)
        }
    }

    func testSameStoreUUIDInDifferentClientsKeepsConsentAndSummariesIndependent() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        context.now = try LocalUsageFixtures.date("2026-12-19T12:00:00Z")
        let database = try SQLiteUsageFixture()
        try database.schema(legacy: false, current: true)
        try database.assistant(id: "a", session: "root", sequence: 0)
        let home = try CodexHistoryFixture()
        _ = try home.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/a.jsonl"
        )
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        let id = UUID()
        for (kind, url) in [(LocalHistorySource.openCode, database.url), (.codex, home.root)] {
            let prepared = try await reader.prepare(url, kind: kind, stores: [])
            let store = LocalHistoryStore(id: id, bookmark: prepared.bookmark, isEnabled: true)
            try preferences.saveList(
                LocalSourceList(stores: [store], isLegacy: false),
                source: kind
            )
        }
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .openCode)
            context.removeSources(history, kind: .codex)
        }
        await history.refresh()?.value
        XCTAssertEqual(history.sourceSummaries.count, 2)
        XCTAssertEqual(history.snapshot.periods.allTime.tokens, 240)
        let codex = LocalHistoryStoreKey(kind: .codex, id: id)
        let openCode = LocalHistoryStoreKey(kind: .openCode, id: id)
        await history.setEnabled(false, key: codex)?.value
        XCTAssertNil(history.sourceSummaries[codex])
        XCTAssertEqual(history.sourceSummaries[openCode]?.tokens, 120)
        XCTAssertEqual(history.selectedStores(.openCode).first?.isEnabled, true)
        XCTAssertEqual(history.snapshot.periods.allTime.tokens, 120)
    }
}
