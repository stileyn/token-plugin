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
        let result = try await reader.read(from: fixture.root, limits: .standard)
        XCTAssertEqual(result.records.count, 4)
        XCTAssertEqual(result.records.reduce(0) { $0 + $1.tokens.total }, 480)
        XCTAssertTrue(result.issues.isEmpty)
        XCTAssertTrue(result.records.allSatisfy { $0.providerID == nil && $0.modelID == "alias" })
        let repeated = try await reader.read(from: fixture.root, limits: .standard)
        XCTAssertEqual(Set(result.records.map(\.identity)), Set(repeated.records.map(\.identity)))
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
        let result = try await KimiUsageReader().read(from: fixture.root, limits: .standard)
        XCTAssertEqual(result.records.count, 5)
        XCTAssertEqual(result.records.reduce(0) { $0 + $1.tokens.total }, 600)
        XCTAssertEqual(result.records.filter { $0.identity.sessionID == "a" }.count, 2)
        XCTAssertEqual(result.records.filter { $0.identity.sessionID == "b" }.count, 2)
        XCTAssertEqual(result.records.filter { $0.identity.sessionID == "c" }.count, 1)
        XCTAssertTrue(result.issues.isEmpty)
    }

    func testMissingOriginAndConflictingPrefixRetainOnlyProvenSuffix() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "a", parent: "missing")
        try self.wire(fixture, id: "a", lines: [self.usage(1_000), self.marker, self.usage(2_001)])
        let result = try await KimiUsageReader().read(from: fixture.root, limits: .standard)
        XCTAssertEqual(result.records.count, 1)
        XCTAssertEqual(result.records.first?.tokens.total, 120)
        XCTAssertFalse(result.issues.isEmpty)
        try self.session(fixture, id: "missing")
        try self.wire(fixture, id: "missing", lines: [self.usage(900)])
        let conflict = try await KimiUsageReader().read(from: fixture.root, limits: .standard)
        XCTAssertEqual(conflict.records.count, 2)
        XCTAssertFalse(conflict.issues.isEmpty)
    }

    func testTruncatedPlainTailRetainsCompleteRecordsWithGap() async throws {
        let fixture = try CodexHistoryFixture()
        try self.session(fixture, id: "a")
        let path = try self.wire(fixture, id: "a", lines: [self.usage(1_000)])
        let handle = try FileHandle(forWritingTo: path)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"type\":\"usage.record\"".utf8))
        try handle.close()
        let result = try await KimiUsageReader().read(from: fixture.root, limits: .standard)
        XCTAssertEqual(result.records.count, 1)
        XCTAssertFalse(result.issues.isEmpty)
    }
}
