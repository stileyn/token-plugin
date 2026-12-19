import Foundation
import XCTest

final class KimiMultiStoreTests: XCTestCase {
    private func usage(_ time: Int) -> String {
        """
        {"type":"usage.record","agentId":"main","model":"alias","time":\(time),
        "usageScope":"turn","usage":{"inputOther":60,"output":20,
        "inputCacheRead":30,"inputCacheCreation":10}}
        """.replacingOccurrences(of: "\n", with: "")
    }

    private func session(
        _ fixture: CodexHistoryFixture,
        id: String,
        parent: String?,
        events: [String]
    ) throws {
        let origin = parent.map { ",\"forkedFrom\":\"\($0)\"" } ?? ""
        let state = "{\"id\":\"\(id)\",\"version\":2,\"createdAt\":2000\(origin)}"
        _ = try fixture.write(Data(state.utf8), path: "sessions/work/\(id)/state.json")
        let header = "{\"type\":\"metadata\",\"protocol_version\":\"1.5\",\"created_at\":1000}"
        let wire = Data(([header] + events).joined(separator: "\n").appending("\n").utf8)
        _ = try fixture.write(wire, path: "sessions/work/\(id)/agents/main/wire.jsonl")
    }

    func testSplitParentAndChildCopyOnlyAddsProvenNewSuffix() async throws {
        let direct = try CodexHistoryFixture()
        let managed = try CodexHistoryFixture()
        let inherited = [self.usage(1_000), self.usage(1_001)]
        try self.session(direct, id: "root", parent: nil, events: inherited)
        let marker = "{\"type\":\"forked\",\"agentId\":\"main\",\"time\":2000}"
        try self.session(managed, id: "child", parent: "root", events: inherited + [marker])
        let reader = KimiUsageReader()
        let copied = try await reader.read(from: [managed.root, direct.root], limits: .standard)
        XCTAssertEqual(copied.history.records.count, 2)
        XCTAssertEqual(Set(copied.history.records.map(\.identity.sessionID)), ["root"])
        XCTAssertTrue(copied.history.issues.isEmpty)
        try self.session(
            managed,
            id: "child",
            parent: "root",
            events: inherited + [marker, self.usage(3_000)]
        )
        let next = try await reader.read(from: [managed.root, direct.root], limits: .standard)
        XCTAssertEqual(next.history.records.count, 3)
        XCTAssertEqual(next.history.records.reduce(0) { $0 + $1.tokens.total }, 360)
        XCTAssertTrue(next.history.issues.isEmpty)
        try self.session(managed, id: "independent", parent: nil, events: [self.usage(1_000)])
        let separate = try await reader.read(from: [managed.root, direct.root], limits: .standard)
        XCTAssertEqual(separate.history.records.count, 4)
        XCTAssertEqual(separate.history.records.reduce(0) { $0 + $1.tokens.total }, 480)
    }

    func testFailedRootLeavesCompletedPeerWithNamedGap() async throws {
        let direct = try CodexHistoryFixture()
        try self.session(direct, id: "root", parent: nil, events: [self.usage(1_000)])
        let missing = direct.root.appendingPathComponent("missing")
        let reader = KimiUsageReader()
        let result = try await reader.read(from: [missing, direct.root], limits: .standard)
        XCTAssertEqual(result.history.records.count, 1)
        XCTAssertEqual(result.failed[missing], "Kimi Code store 1 history unavailable")
        XCTAssertNil(result.stores[missing])
        XCTAssertTrue(try XCTUnwrap(result.stores[direct.root]).issues.isEmpty)
    }

    @MainActor
    func testNativeDashboardResolvesForkAcrossEnabledHomesBeforeAllPeriods() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let direct = try CodexHistoryFixture()
        let managed = try CodexHistoryFixture()
        let inherited = [self.usage(1_797_415_200_000), self.usage(1_797_415_200_001)]
        try self.session(direct, id: "root", parent: nil, events: inherited)
        let marker = "{\"type\":\"forked\",\"agentId\":\"main\",\"time\":2000}"
        try self.session(
            managed,
            id: "child",
            parent: "root",
            events: inherited + [marker, self.usage(1_797_415_200_002)]
        )
        let history = context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        defer { context.removeSources(history, kind: .kimiCode) }
        await history.add(direct.root, kind: .kimiCode)?.value
        await history.add(managed.root, kind: .kimiCode)?.value
        for period in UsagePeriod.allCases {
            let usage = history.snapshot.periods.snapshot(for: period)
            XCTAssertEqual(usage.tokens, 360)
            XCTAssertEqual(usage.requests, 3)
            XCTAssertEqual(usage.rows.reduce(0) { $0 + $1.tokens }, 360)
            XCTAssertTrue(usage.requestsAvailable)
        }
        XCTAssertEqual(history.snapshot.headerPhrases.last?.text, "2 sessions today")
        let key = try context.firstKey(history, kind: .kimiCode)
        await history.setEnabled(false, key: key)?.value
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertTrue(history.snapshot.periods.today.isLowerBound)
        XCTAssertFalse(history.snapshot.periods.today.requestsAvailable)
        await history.setEnabled(true, key: key)?.value
        XCTAssertEqual(history.snapshot.periods.today.tokens, 360)
        XCTAssertTrue(history.snapshot.periods.today.requestsAvailable)
    }
}
