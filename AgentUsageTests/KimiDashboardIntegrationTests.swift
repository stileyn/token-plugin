import Foundation
import XCTest

@MainActor
final class KimiDashboardIntegrationTests: XCTestCase {
    private func fixture() throws -> CodexHistoryFixture {
        let fixture = try CodexHistoryFixture()
        let state = "{\"id\":\"root\",\"version\":2,\"createdAt\":1797328800000}"
        _ = try fixture.write(Data(state.utf8), path: "sessions/work/root/state.json")
        let metadata = """
            {"type":"metadata","protocol_version":"1.5","min_protocol_version":"1.5",
            "created_at":1797328800000}
            """.replacingOccurrences(of: "\n", with: "")
        let data = Data((metadata + "\n" + self.usage(1) + "\n").utf8)
        _ = try fixture.write(data, path: "sessions/work/root/agents/main/wire.jsonl")
        return fixture
    }

    private func usage(_ index: Int) -> String {
        """
        {"type":"usage.record","agentId":"main","model":"kimi-alias",
        "usageScope":"turn","time":\(1_797_415_200_000 + index),
        "usage":{"inputOther":60,"output":20,"inputCacheRead":30,"inputCacheCreation":10}}
        """.replacingOccurrences(of: "\n", with: "")
    }

    private func peer() throws -> SQLiteUsageFixture {
        let peer = try SQLiteUsageFixture()
        try peer.schema(legacy: false, current: true)
        try peer.assistant(id: "reply", session: "root", sequence: 0)
        return peer
    }

    func testIndependentOptInRestorePeriodsRefreshDisableAndRemove() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let kimi = try self.fixture()
        let peer = try self.peer()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .kimiCode)
            context.removeSources(history, kind: .openCode)
        }
        XCTAssertNil(history.selectedStores(.kimiCode).first)
        XCTAssertNil(context.defaults.object(forKey: LocalHistorySource.kimiCode.preferenceKey))
        history.add(peer.url, kind: .openCode)
        try await context.settle(history)
        let preserved = history.selectedStores(.openCode).first
        history.add(kimi.root, kind: .kimiCode)
        try await context.settle(history)
        XCTAssertEqual(history.selectedStores(.openCode).first, preserved)
        XCTAssertNil(history.selectedStores(.codex).first)
        let model = DashboardModel(history: history, quota: nil)
        for period in UsagePeriod.allCases {
            model.selectPeriod(period)
            let usage = model.snapshot.periods.snapshot(for: period)
            XCTAssertEqual(usage.tokens, 240)
            XCTAssertEqual(usage.requests, 2)
            XCTAssertTrue(usage.requestsAvailable)
            XCTAssertEqual(usage.rows.count, 2)
        }
        XCTAssertTrue(model.snapshot.providers.isEmpty)
        XCTAssertEqual(model.snapshot.accountPeriods, .empty)
        history.setEnabled(false, key: try context.firstKey(history, kind: .kimiCode))
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        XCTAssertEqual(history.selectedStores(.kimiCode).first?.isEnabled, false)
        XCTAssertEqual(history.selectedStores(.openCode).first, preserved)
        context.removeSources(history, kind: .kimiCode)
        try await context.settle(history)
        XCTAssertNil(history.selectedStores(.kimiCode).first)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 120)
        let path = kimi.root.appendingPathComponent("sessions/work/root/agents/main/wire.jsonl")
        XCTAssertTrue(FileManager.default.fileExists(atPath: path.path))
    }

    func testManualRefreshAndRestorationReadNewDurableReply() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let kimi = try self.fixture()
        let peer = try self.peer()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .kimiCode)
            context.removeSources(history, kind: .openCode)
        }
        history.add(peer.url, kind: .openCode)
        try await context.settle(history)
        history.add(kimi.root, kind: .kimiCode)
        try await context.settle(history)
        let path = kimi.root.appendingPathComponent("sessions/work/root/agents/main/wire.jsonl")
        let handle = try FileHandle(forWritingTo: path)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((self.usage(2) + "\n").utf8))
        try handle.close()
        history.refresh()
        try await context.settle(history)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 360)
        let restored = context.coordinator(reader: reader)
        defer {
            context.removeSources(restored, kind: .kimiCode)
            context.removeSources(restored, kind: .openCode)
        }
        restored.refresh()
        try await context.settle(restored)
        XCTAssertEqual(restored.snapshot.periods.today.tokens, 360)
    }

    func testKimiFailureKeepsPeerCurrentAndLastGoodKimiSeparate() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let kimi = try self.fixture()
        let peer = try self.peer()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .kimiCode)
            context.removeSources(history, kind: .openCode)
        }
        history.add(peer.url, kind: .openCode)
        try await context.settle(history)
        history.add(kimi.root, kind: .kimiCode)
        try await context.settle(history)
        XCTAssertEqual(context.summary(history, kind: .kimiCode)?.tokens, 120)
        try FileManager.default.removeItem(at: kimi.root.appendingPathComponent("sessions"))
        history.refresh()
        try await context.settle(history)
        let usage = history.snapshot.periods.today
        XCTAssertEqual(usage.tokens, 120)
        XCTAssertTrue(usage.isLowerBound)
        XCTAssertFalse(usage.requestsAvailable)
        XCTAssertTrue(usage.unavailableSources.contains("Kimi Code store 1 history unavailable"))
        XCTAssertEqual(context.summary(history, kind: .kimiCode)?.isStale, true)
        XCTAssertEqual(context.summary(history, kind: .kimiCode)?.tokens, 120)
        context.removeSources(history, kind: .kimiCode)
        try await context.settle(history)
        XCTAssertNil(context.summary(history, kind: .kimiCode))
    }
}
