import Foundation
import XCTest

final class CodexIndexBoundaryTests: XCTestCase {
    func testUnchangedArchiveReusesVerifiedMetadata() throws {
        let fixture = try CodexHistoryFixture()
        let file = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a", "b"], input: 100),
            path: "archived_sessions/a.jsonl.zst",
            compressed: true
        )
        let cold = try CodexJSONLStream(budget: CodexReadBudget(limits: .standard))
            .indexed(file, cached: nil)
        let reused = try CodexJSONLStream(budget: CodexReadBudget(limits: .standard))
            .indexed(file, cached: cold.checkpoint)
        XCTAssertEqual(reused.observations.map(\.record), cold.observations.map(\.record))
        XCTAssertEqual(reused.observations.count, 2)
        XCTAssertEqual(reused.checkpoint.digest, cold.checkpoint.digest)
    }

    func testFailedListingKeepsIndexButGivesNoCurrentCredit() async throws {
        let fixture = try CodexHistoryFixture()
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        let file = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/a.jsonl"
        )
        let reader = CodexUsageReader(indexURL: url)
        let id = UUID()
        let first = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        try await reader.commit(XCTUnwrap(first.plan))
        let hidden = fixture.root.appendingPathComponent("unlisted")
        try FileManager.default.moveItem(at: file.deletingLastPathComponent(), to: hidden)
        let unavailable = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        XCTAssertTrue(unavailable.result.history.records.isEmpty)
        XCTAssertFalse(unavailable.result.failed.isEmpty)
        try await reader.commit(XCTUnwrap(unavailable.plan))
        let scope = try CodexIndexScope(root: fixture.root, storeID: id)
        let database = try CodexIndexDatabase(url: url, budget: CodexReadBudget(limits: .standard))
        XCTAssertNotNil(
            try database.payload(
                scope: scope.identity,
                name: CodexFileInput.key("sessions/a.jsonl")
            )
        )
    }

    func testIncompatibleCheckpointAndUnavailableIndexFallBackToLiveImport() async throws {
        let fixture = try CodexHistoryFixture()
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        _ = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/a.jsonl"
        )
        let reader = CodexUsageReader(indexURL: url)
        let id = UUID()
        let first = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        try await reader.commit(XCTUnwrap(first.plan))
        let database = try CodexIndexDatabase(url: url, budget: CodexReadBudget(limits: .standard))
        let scope = try CodexIndexScope(root: fixture.root, storeID: id)
        let name = CodexFileInput.key("sessions/a.jsonl")
        let payload = try XCTUnwrap(database.payload(scope: scope.identity, name: name))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        object["version"] = CodexCachedFile.parserVersion + 1
        let incompatible = try JSONSerialization.data(withJSONObject: object)
        try database.execute(
            "UPDATE files SET payload = ?, checksum = ?",
            values: [incompatible, Data(CodexFileInput.checksum(incompatible).utf8)]
        )
        let repaired = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        XCTAssertEqual(repaired.result.history.records, first.result.history.records)
        try await reader.commit(XCTUnwrap(repaired.plan))
        let updated = try XCTUnwrap(database.payload(scope: scope.identity, name: name))
        XCTAssertEqual(
            try JSONDecoder().decode(CodexCachedFile.self, from: updated).version,
            CodexCachedFile.parserVersion
        )
        let blocked = fixture.root.appendingPathComponent("blocked")
        try Data().write(to: blocked)
        let uncached = try await CodexUsageReader(
            indexURL: blocked.appendingPathComponent("index.sqlite")
        )
        .read(from: [fixture.root], stores: [fixture.root: id], limits: .standard)
        XCTAssertNil(uncached.plan)
        XCTAssertEqual(uncached.result.history.records, first.result.history.records)
    }

    func testIndexStoresNoTranscriptOrSourceNames() async throws {
        let fixture = try CodexHistoryFixture()
        let canary = "SYNTHETIC_TRANSCRIPT_NOT_ACCOUNTING"
        let filename = "SYNTHETIC_SOURCE_FILENAME"
        let ignored = Data("{\"type\":\"response_item\",\"payload\":\"\(canary)\"}\n".utf8)
        _ = try fixture.write(
            ignored + CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/\(filename).jsonl"
        )
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        let reader = CodexUsageReader(indexURL: url)
        let first = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: UUID()],
            limits: .standard
        )
        try await reader.commit(XCTUnwrap(first.plan))
        let bytes = try Data(contentsOf: url)
        XCTAssertNil(bytes.range(of: Data(canary.utf8)))
        XCTAssertNil(bytes.range(of: Data(filename.utf8)))
        XCTAssertNil(bytes.range(of: Data(fixture.root.path.utf8)))
        XCTAssertEqual(first.result.history.records.count, 1)
    }

    func testCancelledCommitCannotSurvivePurge() async throws {
        let fixture = try CodexHistoryFixture()
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        _ = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/a.jsonl"
        )
        let reader = CodexUsageReader(indexURL: url)
        let id = UUID()
        let first = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        let plan = try XCTUnwrap(first.plan)
        let gate = LocalReadGate()
        defer { Task { await gate.finish() } }
        let cancelled = Task {
            _ = await gate.read()
            try await reader.commit(plan)
        }
        try await gate.wait(
            for: 1,
            deadline: .now.advanced(by: .seconds(LocalHistoryTestContext.timeoutSeconds))
        )
        cancelled.cancel()
        await gate.complete(1, records: [])
        do {
            try await cancelled.value
            XCTFail("Expected cancellation before commit")
        } catch is CancellationError {
            try await reader.purge(keeping: [], limits: .standard)
        }
        try await reader.commit(plan)
        let scope = try CodexIndexScope(root: fixture.root, storeID: id)
        let database = try CodexIndexDatabase(url: url, budget: CodexReadBudget(limits: .standard))
        XCTAssertNil(
            try database.payload(
                scope: scope.identity,
                name: CodexFileInput.key("sessions/a.jsonl")
            )
        )
    }

    func testCancellationAfterCommitAndLatePlanCannotSurvivePurge() async throws {
        let fixture = try CodexHistoryFixture()
        let url = fixture.root.appendingPathComponent("cache/index.sqlite")
        _ = try fixture.write(
            CodexHistoryFixture.responses("root", replies: ["a"], input: 100),
            path: "sessions/a.jsonl"
        )
        let reader = CodexUsageReader(indexURL: url)
        let id = UUID()
        let first = try await reader.read(
            from: [fixture.root],
            stores: [fixture.root: id],
            limits: .standard
        )
        let plan = try XCTUnwrap(first.plan)
        let gate = LocalReadGate()
        defer { Task { await gate.finish() } }
        let committed = Task {
            try await reader.commit(plan)
            _ = await gate.read()
            try Task.checkCancellation()
        }
        try await gate.wait(
            for: 1,
            deadline: .now.advanced(by: .seconds(LocalHistoryTestContext.timeoutSeconds))
        )
        committed.cancel()
        try await reader.purge(keeping: [], limits: .standard)
        await gate.complete(1, records: [])
        do {
            try await committed.value
            XCTFail("Expected cancellation after commit")
        } catch is CancellationError {
            try await reader.commit(plan)
        }
        let scope = try CodexIndexScope(root: fixture.root, storeID: id)
        let database = try CodexIndexDatabase(url: url, budget: CodexReadBudget(limits: .standard))
        XCTAssertNil(
            try database.payload(
                scope: scope.identity,
                name: CodexFileInput.key("sessions/a.jsonl")
            )
        )
    }
}
