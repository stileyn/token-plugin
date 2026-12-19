import Foundation
import XCTest

final class KimiUsageReaderTests: XCTestCase {
    private var marker: String {
        "{\"type\":\"forked\",\"agentId\":\"main\",\"time\":2000}"
    }

    private func usage(_ time: Int, agent: String = "main", scope: String = "turn") -> String {
        """
        {"type":"usage.record","agentId":"\(agent)","model":"alias","time":\(time),
        "usageScope":"\(scope)","usage":{"inputOther":60,"output":20,
        "inputCacheRead":30,"inputCacheCreation":10}}
        """.replacingOccurrences(of: "\n", with: "")
    }

    private func session(
        _ fixture: CodexHistoryFixture, id: String, parent: String? = nil
    ) throws {
        let origin = parent.map { ",\"forkedFrom\":\"\($0)\"" } ?? ""
        _ = try fixture.write(
            Data("{\"id\":\"\(id)\",\"version\":2,\"createdAt\":2000\(origin)}".utf8),
            path: "sessions/work/\(id)/state.json"
        )
    }

    @discardableResult
    private func wire(
        _ fixture: CodexHistoryFixture,
        id: String,
        lines: [String],
        agent: String = "main",
        created: Int = 1_000
    ) throws -> URL {
        let metadata = """
            {"type":"metadata","protocol_version":"1.5","min_protocol_version":"1.5",
            "created_at":\(created)}
            """.replacingOccurrences(of: "\n", with: "")
        return try fixture.write(
            Data(([metadata] + lines).joined(separator: "\n").appending("\n").utf8),
            path: "sessions/work/\(id)/agents/\(agent)/wire.jsonl"
        )
    }

    func testMainChildCompactionAndRepeatedStatusUseOnlyDurableCalls() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "root")
        let lines = [
            self.usage(1_000), self.usage(1_000), self.usage(1_001, scope: "session"),
            "{\"type\":\"agent.status_updated\",\"usage\":{\"total\":90000}}",
            "{\"type\":\"context.append_message\",\"message\":{\"usage\":90000}}",
        ]
        let main = try self.wire(fixture, id: "root", lines: lines)
        let child = [self.usage(1_002, agent: "child")]
        try self.wire(fixture, id: "root", lines: child, agent: "child")
        let bytes = try Data(contentsOf: main)
        let reader = KimiUsageReader()
        let result = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 4)
        XCTAssertEqual(result.history.records.reduce(0) { $0 + $1.tokens.total }, 480)
        XCTAssertTrue(result.history.issues.isEmpty)
        let attributed = result.history.records.allSatisfy { record in
            record.providerID == nil && record.modelID == "alias"
        }
        XCTAssertTrue(attributed)
        let repeated = try await reader.read(from: [fixture.root], limits: .standard)
        let originalIDs = Set(result.history.records.map(\.identity))
        XCTAssertEqual(originalIDs, Set(repeated.history.records.map(\.identity)))
        XCTAssertEqual(try Data(contentsOf: main), bytes)
    }

    func testSessionAndNestedForksKeepOriginalsNewSuffixAndNewChild() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "a")
        try self.session(fixture, id: "b", parent: "a")
        try self.session(fixture, id: "c", parent: "b")
        let original = [self.usage(1_000), self.usage(1_001)]
        try self.wire(fixture, id: "a", lines: original)
        let copied = original + [self.marker, self.usage(2_001)]
        try self.wire(fixture, id: "b", lines: copied)
        try self.wire(fixture, id: "c", lines: copied + [self.marker, self.usage(2_002)])
        try self.wire(
            fixture,
            id: "b",
            lines: [self.usage(2_003, agent: "new-child")],
            agent: "new-child",
            created: 2_001
        )
        let result = try await KimiUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 5)
        XCTAssertEqual(result.history.records.reduce(0) { $0 + $1.tokens.total }, 600)
        XCTAssertEqual(result.history.records.filter { $0.identity.sessionID == "a" }.count, 2)
        XCTAssertEqual(result.history.records.filter { $0.identity.sessionID == "b" }.count, 2)
        XCTAssertEqual(result.history.records.filter { $0.identity.sessionID == "c" }.count, 1)
        XCTAssertTrue(result.history.issues.isEmpty)
    }

    func testMissingOriginAndConflictingPrefixRetainOnlyProvenSuffix() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "a", parent: "missing")
        try self.wire(fixture, id: "a", lines: [self.usage(1_000), self.marker, self.usage(2_001)])
        let result = try await KimiUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 1)
        XCTAssertEqual(result.history.records.first?.tokens.total, 120)
        XCTAssertFalse(result.history.issues.isEmpty)
        try self.session(fixture, id: "missing")
        try self.wire(fixture, id: "missing", lines: [self.usage(900)])
        let conflict = try await KimiUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(conflict.history.records.count, 2)
        XCTAssertFalse(conflict.history.issues.isEmpty)
    }

    func testTruncatedPlainTailRetainsCompleteRecordsWithGap() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "a")
        let path = try self.wire(fixture, id: "a", lines: [self.usage(1_000)])
        let handle = try FileHandle(forWritingTo: path)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"type\":\"usage.record\"".utf8))
        try handle.close()
        let result = try await KimiUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 1)
        XCTAssertFalse(result.history.issues.isEmpty)
    }
    func testExistingEmptyWireIsPartialButMetadataOnlyAndEmptyStoreAreKnownEmpty() async throws {
        let fixture = try CodexHistoryFixture()
        try FileManager.default.createDirectory(
            at: fixture.root.appendingPathComponent("sessions"), withIntermediateDirectories: true
        )
        let reader = KimiUsageReader()
        let emptyStore = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertTrue(emptyStore.history.records.isEmpty)
        XCTAssertTrue(emptyStore.history.issues.isEmpty)
        try self.session(fixture, id: "a")
        let path = try self.wire(fixture, id: "a", lines: [])
        let metadataOnly = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertTrue(metadataOnly.history.records.isEmpty)
        XCTAssertTrue(metadataOnly.history.issues.isEmpty)
        try Data().write(to: path)
        let emptyWire = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertTrue(emptyWire.history.records.isEmpty)
        XCTAssertTrue(emptyWire.history.issues.contains("Kimi unsupported wire format"))
    }

    func testCopiedUsageMultiplicityCannotMatchOneParentEventTwice() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "a")
        try self.session(fixture, id: "b", parent: "a")
        try self.wire(fixture, id: "a", lines: [self.usage(1_000)])
        let copied = [self.usage(1_000), self.usage(1_000), self.marker, self.usage(2_001)]
        try self.wire(fixture, id: "b", lines: copied)
        let result = try await KimiUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 2)
        XCTAssertTrue(result.history.issues.contains("Kimi ambiguous inherited usage excluded"))
    }

    func testDuplicateWorkspaceCopiesAndConflictingOrdinalAreReconciled() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "a")
        let path = try self.wire(fixture, id: "a", lines: [self.usage(1_000)])
        let source = path.deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let destination = fixture.root.appendingPathComponent("sessions/other/a")
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try FileManager.default.copyItem(at: source, to: destination)
        let reader = KimiUsageReader()
        let exact = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(exact.history.records.count, 1)
        XCTAssertTrue(exact.history.issues.isEmpty)
        let otherWire = destination.appendingPathComponent("agents/main/wire.jsonl")
        let bytes = try String(contentsOf: otherWire, encoding: .utf8)
        try bytes.replacingOccurrences(of: "\"output\":20", with: "\"output\":21")
            .write(to: otherWire, atomically: true, encoding: .utf8)
        let conflict = try await reader.read(from: [fixture.root], limits: .standard)
        XCTAssertTrue(conflict.history.records.isEmpty)
        XCTAssertTrue(conflict.history.issues.contains("Kimi conflicting usage copies excluded"))
    }

    func testCyclesStayPartialAndPreserveUnambiguousNewSuffix() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "a", parent: "b")
        try self.session(fixture, id: "b", parent: "a")
        try self.wire(fixture, id: "a", lines: [self.usage(1_000), self.marker, self.usage(2_001)])
        try self.wire(fixture, id: "b", lines: [self.usage(1_000), self.marker, self.usage(2_002)])
        let result = try await KimiUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 2)
        XCTAssertTrue(result.history.issues.contains("Kimi cyclic fork provenance"))
    }

    func testFileLimitRetainsStablePeerAndGlobalLimitAndCancellationFailBoundedly() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "a")
        try self.session(fixture, id: "b")
        try self.wire(fixture, id: "a", lines: [self.usage(1_000)])
        try self.wire(fixture, id: "b", lines: [String(repeating: "x", count: 300)])
        let standard = CodexReadLimits.standard
        let limits = CodexReadLimits(
            timeout: standard.timeout,
            maximumFiles: standard.maximumFiles,
            maximumInputBytes: standard.maximumInputBytes,
            maximumExpandedBytes: standard.maximumExpandedBytes,
            maximumRecordBytes: 256,
            maximumRecords: standard.maximumRecords,
            chunkBytes: 128,
            maximumWindowLog: standard.maximumWindowLog
        )
        let reader = KimiUsageReader()
        let partial = try await reader.read(from: [fixture.root], limits: limits)
        XCTAssertEqual(partial.history.records.count, 1)
        XCTAssertTrue(partial.history.issues.contains("Kimi file limit reached"))
        let blocked = CodexReadLimits(
            timeout: standard.timeout,
            maximumFiles: 1,
            maximumInputBytes: standard.maximumInputBytes,
            maximumExpandedBytes: standard.maximumExpandedBytes,
            maximumRecordBytes: standard.maximumRecordBytes,
            maximumRecords: standard.maximumRecords,
            chunkBytes: standard.chunkBytes,
            maximumWindowLog: standard.maximumWindowLog
        )
        do {
            _ = try await reader.read(from: [fixture.root], limits: blocked)
            XCTFail("Expected aggregate bound")
        } catch { XCTAssertEqual(error as? CodexReadError, .limitExceeded) }
        let root = fixture.root
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.read(from: [root], limits: .standard)
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch { XCTAssertTrue(error is CancellationError) }
    }
    func testSymbolicSessionCannotBringExternalHistoryIntoSelectedHome() async throws {
        let fixture = try CodexHistoryFixture()
        let external = try CodexHistoryFixture()
        try self.session(fixture, id: "a")
        try self.wire(fixture, id: "a", lines: [self.usage(1_000)])
        try self.session(external, id: "b")
        try self.wire(external, id: "b", lines: [self.usage(1_001), self.usage(1_002)])
        try FileManager.default.createSymbolicLink(
            at: fixture.root.appendingPathComponent("sessions/work/b"),
            withDestinationURL: external.root.appendingPathComponent("sessions/work/b")
        )
        let result = try await KimiUsageReader().read(from: [fixture.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 1)
        XCTAssertEqual(result.history.records.first?.identity.sessionID, "a")
        XCTAssertTrue(result.history.issues.contains("Kimi symbolic or remote history excluded"))
    }
}
