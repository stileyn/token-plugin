import Foundation
import XCTest

final class CodexIncrementalTests: XCTestCase {
    private func content(_ replies: [String]) -> Data {
        CodexHistoryFixture.responses("root", replies: replies, input: 100)
    }

    private func compare(
        _ reader: CodexUsageReader,
        fixture: CodexHistoryFixture,
        id: UUID
    ) async throws -> UUID? {
        let indexed = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        let clean = try await CodexUsageReader(indexURL: nil).read(
            from: [fixture.root],
            limits: .standard
        )
        let actual = Dictionary(
            uniqueKeysWithValues: indexed.result.history.records.map { ($0.identity, $0) }
        )
        let expected = Dictionary(
            uniqueKeysWithValues: clean.history.records.map { ($0.identity, $0) }
        )
        XCTAssertEqual(actual, expected)
        XCTAssertEqual(indexed.result.history.issues, clean.history.issues)
        if let plan = indexed.plan { try await reader.commit(plan) }
        return indexed.plan
    }

    func testIndexTransactionStoresCheckpoint() throws {
        let fixture = try CodexHistoryFixture()
        let file = try fixture.write(self.content(["a"]), path: "sessions/a.jsonl")
        let budget = try CodexReadBudget(limits: .standard)
        let checkpoint = try CodexJSONLStream(budget: budget).indexed(file, cached: nil).checkpoint
        let index = try CodexHistoryIndex(
            url: fixture.root.appendingPathComponent("cache/index.sqlite"),
            budget: budget
        )
        let scope = try CodexIndexScope(root: fixture.root, storeID: UUID())
        let name = CodexFileInput.key("sessions/a.jsonl")
        try index.commit([CodexIndexDelta(scope: scope, files: [name: checkpoint], names: [name])])
        XCTAssertNotNil(index.cached(scope: scope, name: name, compressed: false))
    }

    func testCleanReuseAppendTruncateReplaceAndDeleteMatchLiveImport() async throws {
        let fixture = try CodexHistoryFixture()
        let index = fixture.root.appendingPathComponent("cache/index.sqlite")
        let reader = CodexUsageReader(indexURL: index)
        let id = UUID()
        let file = try fixture.write(self.content(["a"]), path: "sessions/a.jsonl")
        _ = try fixture.write(
            self.content(["archive"]),
            path: "archived_sessions/a.jsonl.zst",
            compressed: true
        )
        let plan = try await self.compare(reader, fixture: fixture, id: id)
        XCTAssertNotNil(plan)
        let reused = try await self.compare(reader, fixture: fixture, id: id)
        XCTAssertNotNil(reused)
        try self.content(["a", "b"]).write(to: file)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        try self.content(["a"]).write(to: file)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        try self.content(["replacement"]).write(to: file, options: .atomic)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        try FileManager.default.removeItem(at: file)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        let database = try CodexIndexDatabase(
            url: index,
            budget: CodexReadBudget(limits: .standard)
        )
        let scope = try CodexIndexScope(root: fixture.root, storeID: id)
        XCTAssertNil(
            try database.payload(
                scope: scope.identity,
                name: CodexFileInput.key("sessions/a.jsonl")
            )
        )
    }

    func testUnterminatedCompleteAndRepairedDamagedTailCountExactlyOnce() async throws {
        let fixture = try CodexHistoryFixture()
        let reader = CodexUsageReader(
            indexURL: fixture.root.appendingPathComponent("cache/index.sqlite")
        )
        let id = UUID()
        let complete = self.content(["a", "b"])
        let file = try fixture.write(Data(complete.dropLast()), path: "sessions/a.jsonl")
        _ = try await self.compare(reader, fixture: fixture, id: id)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("\n{\"type\":".utf8))
        try handle.close()
        _ = try await self.compare(reader, fixture: fixture, id: id)
        try self.content(["a", "b", "c"]).write(to: file)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        let result = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        XCTAssertEqual(result.result.history.records.count, 3)
        XCTAssertTrue(result.result.history.issues.isEmpty)
    }

    func testPrefixCoveragePersistsButTailIssueIsRecalculated() throws {
        let fixture = try CodexHistoryFixture()
        let data = Data("invalid\n".utf8) + self.content(["a"]) + Data("broken".utf8)
        let file = try fixture.write(data, path: "sessions/a.jsonl")
        let initial = try CodexJSONLStream(budget: CodexReadBudget(limits: .standard)).indexed(
            file,
            cached: nil
        )
        XCTAssertTrue(initial.checkpoint.issues.contains("Codex invalid record"))
        try (Data("invalid\n".utf8) + self.content(["a", "b"])).write(to: file)
        let resumed = try CodexJSONLStream(budget: CodexReadBudget(limits: .standard)).indexed(
            file,
            cached: initial.checkpoint
        )
        XCTAssertEqual(resumed.observations.count, 2)
        XCTAssertTrue(resumed.issues.contains("Codex invalid record"))
    }

    func testPurgeRejectsStagedPlanBeforeAndAfterCommit() async throws {
        let fixture = try CodexHistoryFixture()
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        let reader = CodexUsageReader(indexURL: url)
        let id = UUID()
        _ = try fixture.write(self.content(["a"]), path: "sessions/a.jsonl")
        let first = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        let plan = try XCTUnwrap(first.plan)
        try await reader.purge(keeping: [], limits: .standard)
        try await reader.commit(plan)
        let scope = try CodexIndexScope(root: fixture.root, storeID: id)
        let name = CodexFileInput.key("sessions/a.jsonl")
        var database = try CodexIndexDatabase(url: url, budget: CodexReadBudget(limits: .standard))
        XCTAssertNil(try database.payload(scope: scope.identity, name: name))
        let second = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        try await reader.commit(XCTUnwrap(second.plan))
        database = try CodexIndexDatabase(url: url, budget: CodexReadBudget(limits: .standard))
        XCTAssertNotNil(try database.payload(scope: scope.identity, name: name))
        try await reader.purge(keeping: [], limits: .standard)
        try await reader.commit(plan)
        XCTAssertNil(try database.payload(scope: scope.identity, name: name))
    }

    func testValidLookingPayloadDamageFallsBackAndWarmReuseDoesNotWrite() async throws {
        let fixture = try CodexHistoryFixture()
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        _ = try fixture.write(
            self.content(["a"]),
            path: "archived_sessions/a.jsonl.zst",
            compressed: true
        )
        let reader = CodexUsageReader(indexURL: url)
        let id = UUID()
        _ = try await self.compare(reader, fixture: fixture, id: id)
        let before = try Data(contentsOf: url)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        XCTAssertEqual(try Data(contentsOf: url), before)
        let database = try CodexIndexDatabase(url: url, budget: CodexReadBudget(limits: .standard))
        let scope = try CodexIndexScope(root: fixture.root, storeID: id)
        let name = CodexFileInput.key("archived_sessions/a.jsonl.zst")
        let payload = try XCTUnwrap(database.payload(scope: scope.identity, name: name))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        object["observations"] = []
        try database.execute(
            "UPDATE files SET payload = ?",
            values: [JSONSerialization.data(withJSONObject: object)]
        )
        _ = try await self.compare(reader, fixture: fixture, id: id)
        let recovered = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        XCTAssertEqual(recovered.result.history.records.count, 1)
    }

    func testChangedArchivesAndClearedOrCorruptIndexMatchLiveImport() async throws {
        let fixture = try CodexHistoryFixture()
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        let file = try fixture.write(
            self.content(["a"]),
            path: "archived_sessions/a.jsonl.zst",
            compressed: true
        )
        let reader = CodexUsageReader(indexURL: url)
        let id = UUID()
        _ = try await self.compare(reader, fixture: fixture, id: id)
        let changed = try CodexHistoryFixture.compress(self.content(["b", "c"]))
        try changed.write(to: file)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        try Data(changed.dropLast()).write(to: file)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        try changed.write(to: file, options: .atomic)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        try FileManager.default.removeItem(at: url)
        _ = try await self.compare(reader, fixture: fixture, id: id)
        try Data("corrupt disposable cache".utf8).write(to: url)
        try await reader.purge(keeping: [id], limits: .standard)
        let repaired = try await self.compare(reader, fixture: fixture, id: id)
        XCTAssertNotNil(repaired)
        try FileManager.default.removeItem(at: file)
        _ = try await self.compare(reader, fixture: fixture, id: id)
    }
}
