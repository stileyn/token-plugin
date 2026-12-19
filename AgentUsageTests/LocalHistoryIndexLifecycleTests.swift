import Foundation
import XCTest

@MainActor
final class LocalHistoryIndexLifecycleTests: XCTestCase {
    func testDisableAndRemovePurgeEvenLastSourceAndRejectLatePlan() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        context.now = try LocalUsageFixtures.date("2026-12-19T12:00:00Z")
        let fixture = try CodexHistoryFixture()
        _ = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/a.jsonl"
        )
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits, cacheURL: url)
        let history = context.coordinator(reader: reader)
        await history.add(fixture.root, kind: .codex)?.value
        let key = try context.firstKey(history, kind: .codex)
        let scope = try CodexIndexScope(root: fixture.root, storeID: key.id)
        let name = CodexFileInput.key("sessions/a.jsonl")
        let database = try CodexIndexDatabase(url: url, budget: CodexReadBudget(limits: .standard))
        XCTAssertNotNil(try database.payload(scope: scope.identity, name: name))
        let staged = try await reader.readSources(history.sources, cached: nil, gaps: [])
        await history.setEnabled(false, key: key)?.value
        try await reader.commitCache(staged.codexCachePlan)
        XCTAssertNil(try database.payload(scope: scope.identity, name: name))
        XCTAssertTrue(history.snapshot.periods.allUnavailable)
        await history.setEnabled(true, key: key)?.value
        XCTAssertNotNil(try database.payload(scope: scope.identity, name: name))
        await history.remove(key: key)?.value
        XCTAssertNil(try database.payload(scope: scope.identity, name: name))
    }

    func testLegacyBypassesPersistenceWithoutRewritingPreference() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try CodexHistoryFixture()
        _ = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/a.jsonl"
        )
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits, cacheURL: url)
        let store = try await reader.prepare(fixture.root, kind: .codex, stores: [])
        let bytes = try JSONEncoder().encode(
            LocalSourceSelection(bookmark: store.bookmark, isEnabled: true)
        )
        context.defaults.set(bytes, forKey: LocalHistorySource.codex.preferenceKey)
        let history = context.coordinator(reader: reader)
        await history.refresh()?.value
        XCTAssertEqual(context.defaults.data(forKey: LocalHistorySource.codex.preferenceKey), bytes)
        XCTAssertTrue(try XCTUnwrap(history.sources[.codex]).isLegacy)
        let first = try await reader.readSources(history.sources, cached: nil, gaps: [])
        XCTAssertNil(first.codexCachePlan)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(first.history.records.count, 1)
    }
}
