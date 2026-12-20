import Foundation
import XCTest

@MainActor
final class QuotaSubscriptionLayoutPersistenceTests: XCTestCase {
    func testRestartRestoresSavedHiddenLayoutWithoutWork() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let kimi = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "kimi-account"
        )
        let command = try QuotaLayoutTestSupport.apiConnection(
            kind: .commandCode,
            account: "command-account"
        )
        XCTAssertTrue(fixture.quota.restore(kimi))
        XCTAssertTrue(fixture.quota.restore(command))
        let kimiToken = try QuotaLayoutTestSupport.token(kimi)
        let commandToken = try QuotaLayoutTestSupport.token(command)
        XCTAssertTrue(fixture.quota.moveSubscription(commandToken, .before(kimiToken)))
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(false, token: kimiToken))
        let restarted = QuotaLayoutTestSupport.restart(
            fixture,
            initial: [(kimi, true), (command, true)]
        )
        XCTAssertEqual(restarted.providers.map(\.subscriptionID), [commandToken])
        XCTAssertTrue(restarted.setEnabled(true, id: kimi.id))
        XCTAssertFalse(restarted.refresh())
        restarted.didWake()
        let hiddenCalls = await fixture.gate.calls
        XCTAssertTrue(hiddenCalls.isEmpty)
        restarted.panelClosed()
    }

    func testShowAfterRestartRequestsFreshReadingAtHiddenSlot() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let kimi = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "kimi-account"
        )
        let command = try QuotaLayoutTestSupport.apiConnection(
            kind: .commandCode,
            account: "command-account"
        )
        XCTAssertTrue(fixture.quota.restore(kimi))
        XCTAssertTrue(fixture.quota.restore(command))
        let kimiToken = try QuotaLayoutTestSupport.token(kimi)
        let commandToken = try QuotaLayoutTestSupport.token(command)
        XCTAssertTrue(fixture.quota.moveSubscription(commandToken, .before(kimiToken)))
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(false, token: kimiToken))
        let restarted = QuotaLayoutTestSupport.restart(
            fixture,
            initial: [(kimi, true), (command, true)]
        )
        XCTAssertTrue(restarted.setEnabled(true, id: kimi.id))
        XCTAssertTrue(restarted.setSubscriptionVisible(true, token: kimiToken))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let fresh = try QuotaLayoutTestSupport.singleReading(
            kimi,
            plan: "Renewed",
            name: "Monthly",
            used: 10,
            now: fixture.context.now
        )
        await fixture.gate.complete(kimi.id, result: .success(fresh))
        try await QuotaLayoutTestSupport.settle(
            restarted,
            deadline: fixture.context.deadline
        )
        XCTAssertEqual(restarted.connections[kimi.id]?.plan, "Renewed")
        XCTAssertEqual(restarted.providers.map(\.subscriptionID), [commandToken, kimiToken])
        restarted.panelClosed()
    }

    func testNewProviderAppendsAndDisconnectedEntriesStayManageable() throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let kimi = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "kimi-account"
        )
        let command = try QuotaLayoutTestSupport.apiConnection(
            kind: .commandCode,
            account: "command-account"
        )
        XCTAssertTrue(fixture.quota.restore(kimi))
        XCTAssertTrue(fixture.quota.restore(command))
        let kimiToken = try QuotaLayoutTestSupport.token(kimi)
        let commandToken = try QuotaLayoutTestSupport.token(command)
        XCTAssertTrue(fixture.quota.moveSubscription(commandToken, .before(kimiToken)))
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(false, token: kimiToken))
        let restarted = QuotaLayoutTestSupport.restart(
            fixture,
            initial: [(kimi, true), (command, true)]
        )
        let newPeer = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "new-kimi-peer"
        )
        let newToken = try QuotaLayoutTestSupport.token(newPeer)
        XCTAssertTrue(restarted.restore(newPeer))
        XCTAssertEqual(restarted.subscriptionLayout.order, [commandToken, kimiToken, newToken])
        XCTAssertEqual(
            restarted.subscriptionSettingsEntries.map(\.localLabel),
            ["Subscription 1", "Subscription 2", "Subscription 3"]
        )
        let disconnected = QuotaLayoutTestSupport.restart(fixture, initial: [])
        XCTAssertEqual(disconnected.providers.map(\.subscriptionID), [commandToken, newToken])
        let placeholder = try XCTUnwrap(
            disconnected.providers.first { $0.subscriptionID == commandToken }
        )
        XCTAssertEqual(placeholder.status, "Connection required")
        let hidden = try XCTUnwrap(
            disconnected.subscriptionSettingsEntries.first { $0.id == kimiToken }
        )
        XCTAssertTrue(hidden.isHidden)
        XCTAssertFalse(hidden.isConnected)
        XCTAssertTrue(disconnected.setSubscriptionVisible(true, token: kimiToken))
        XCTAssertEqual(
            disconnected.providers.map(\.subscriptionID),
            [commandToken, kimiToken, newToken]
        )
        XCTAssertEqual(disconnected.providers[1].name, "Kimi Code · China")
    }

    func testUnknownTokensAndDuplicatesArePreservedAcrossLayoutWrites() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let raw = Data(
            """
            {"version":1,"order":["future-block","client:codex","client:codex"],"hidden":["future-block"]}
            """.utf8
        )
        context.defaults.set(raw, forKey: QuotaConsentPreferences.subscriptionLayout)
        let coordinator = QuotaLayoutTestSupport.coordinator(context)
        XCTAssertEqual(coordinator.subscriptionLayout.order, ["future-block", "client:codex"])
        XCTAssertTrue(coordinator.subscriptionLayout.isHidden("future-block"))
        XCTAssertEqual(coordinator.providers.map(\.name), ["Codex"])
        XCTAssertEqual(coordinator.providers.first?.status, "Connection required")
        XCTAssertNil(coordinator.subscriptionLayoutIssue)
        XCTAssertTrue(coordinator.setSubscriptionVisible(false, token: "client:codex"))
        let stored = try XCTUnwrap(
            context.defaults.data(forKey: QuotaConsentPreferences.subscriptionLayout)
        )
        let decoded = try JSONDecoder().decode(QuotaSubscriptionLayoutRecord.self, from: stored)
        XCTAssertEqual(decoded.order, ["future-block", "client:codex"])
        XCTAssertEqual(decoded.hidden, ["future-block", "client:codex"])
    }

    func testCorruptLayoutIsLeftUnchangedAndReportsIssue() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let corrupt = Data("not-a-layout".utf8)
        context.defaults.set(corrupt, forKey: QuotaConsentPreferences.subscriptionLayout)
        let coordinator = QuotaLayoutTestSupport.coordinator(context)
        XCTAssertNotNil(coordinator.subscriptionLayoutIssue)
        let connection = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "kimi"
        )
        XCTAssertTrue(coordinator.restore(connection))
        let token = try QuotaLayoutTestSupport.token(connection)
        XCTAssertTrue(coordinator.setSubscriptionVisible(false, token: token))
        XCTAssertEqual(
            context.defaults.data(forKey: QuotaConsentPreferences.subscriptionLayout),
            corrupt
        )
        XCTAssertNotNil(coordinator.subscriptionLayoutIssue)
    }
}
