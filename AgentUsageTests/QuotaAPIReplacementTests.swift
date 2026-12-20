import Foundation
import XCTest

@MainActor
final class QuotaAPIReplacementTests: XCTestCase {
    func testSecondPeerReplacementRetiresOnlyItsPinnedCopy() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let firstKey = try QuotaAPIKey(id: UUID(), value: "fixture-first")
        let secondKey = try QuotaAPIKey(id: UUID(), value: "fixture-second")
        _ = try await installAPI(
            preparedAPI(key: firstKey, now: fixture.context.now),
            fixture: fixture,
            setupIndex: 0
        )
        let secondID = try await installAPI(
            preparedAPI(key: secondKey, now: fixture.context.now),
            fixture: fixture,
            setupIndex: 1
        )
        let save = try XCTUnwrap(fixture.quota.saveKey(secondID))
        await save.value
        let saved = try XCTUnwrap(fixture.quota.connections[secondID]?.savedKey)
        let replacementKey = try QuotaAPIKey(id: UUID(), value: "fixture-replacement")
        let replacement = try preparedAPI(key: replacementKey, now: fixture.context.now)
        let binding = try XCTUnwrap(replacement.binding.api)
        let task = try XCTUnwrap(fixture.quota.connect(.api(binding), replacing: secondID))
        try await fixture.gate.waitForSetup(3, deadline: fixture.context.deadline)
        await fixture.gate.completeSetup(2, result: .success(replacement))
        await task.value
        XCTAssertEqual(fixture.quota.connections.count, 2)
        XCTAssertNil(fixture.quota.connections[secondID])
        XCTAssertNotNil(
            fixture.quota.connections.values.first { state in
                state.connection.apiBinding?.key.id == firstKey.id
            }
        )
        XCTAssertNotNil(
            fixture.quota.connections.values.first { state in
                state.connection.apiBinding?.key.id == replacementKey.id
            }
        )
        try await fixture.secrets.wait(
            for: .forget,
            count: 1,
            deadline: fixture.context.deadline
        )
        let stored = await fixture.secrets.contains(saved)
        XCTAssertFalse(stored)
    }

    func testReplacementTargetRequiresCurrentExactProviderRow() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let firstKey = try QuotaAPIKey(id: UUID(), value: "fixture-first")
        let secondKey = try QuotaAPIKey(id: UUID(), value: "fixture-second")
        _ = try await installAPI(
            preparedAPI(key: firstKey, now: fixture.context.now),
            fixture: fixture,
            setupIndex: 0
        )
        let secondID = try await installAPI(
            preparedAPI(key: secondKey, now: fixture.context.now),
            fixture: fixture,
            setupIndex: 1
        )
        let target = QuotaReplacementTarget(id: secondID, kind: .api(.commandCode))
        XCTAssertNotNil(
            target.current(
                in: fixture.quota.connections,
                expectedKind: .api(.commandCode)
            )
        )
        XCTAssertNil(
            target.current(
                in: fixture.quota.connections,
                expectedKind: .api(.kimiChina)
            )
        )
        XCTAssertNil(
            QuotaReplacementTarget(id: UUID(), kind: .api(.commandCode)).current(
                in: fixture.quota.connections,
                expectedKind: .api(.commandCode)
            )
        )
    }

    func testVanishedReplacementCannotBecomeAnAdd() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let originalKey = try QuotaAPIKey(id: UUID(), value: "fixture-original")
        let original = try preparedAPI(key: originalKey, now: fixture.context.now)
        let id = try await installAPI(original, fixture: fixture, setupIndex: 0)
        fixture.quota.disconnect(id)
        let newKey = try QuotaAPIKey(id: UUID(), value: "fixture-new")
        let binding = QuotaAPIBinding(kind: .commandCode, key: newKey)
        XCTAssertNil(fixture.quota.connect(.api(binding), replacing: id))
        XCTAssertTrue(fixture.quota.connections.isEmpty)
    }

    private func makeHiddenPeerFixture() throws -> QuotaTestFixture {
        let fixture = try QuotaTestFixture()
        let hidden = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "hidden-account"
        )
        let peer = try QuotaLayoutTestSupport.apiConnection(
            kind: .kimiChina,
            account: "visible-account"
        )
        XCTAssertTrue(fixture.quota.restore(hidden))
        XCTAssertTrue(fixture.quota.restore(peer))
        let hiddenToken = try QuotaLayoutTestSupport.token(hidden)
        XCTAssertTrue(fixture.quota.setSubscriptionVisible(false, token: hiddenToken))
        return fixture
    }

    private func connectionState(
        _ fixture: QuotaTestFixture,
        account: String
    ) throws -> QuotaConnectionState {
        try XCTUnwrap(
            fixture.quota.connections.values.first { state in
                state.connection.expectedIdentity?.accountID == account
            }
        )
    }

    private func replacementAvailability(
        _ target: QuotaReplacementTarget,
        in quota: QuotaCoordinator
    ) -> QuotaReplacementTarget.Availability {
        target.availability(
            in: quota.connections,
            expectedKind: .api(.kimiChina),
            layout: quota.subscriptionLayout
        )
    }

    func testHiddenReplacementAvailabilityAndOwnerRejection() throws {
        let fixture = try self.makeHiddenPeerFixture()
        defer { fixture.close() }
        let quota = fixture.quota
        let hidden = try self.connectionState(fixture, account: "hidden-account")
        let peer = try self.connectionState(fixture, account: "visible-account")
        let expected = QuotaSetupKind.api(.kimiChina)
        let hiddenTarget = QuotaReplacementTarget(id: hidden.id, kind: expected)
        let peerTarget = QuotaReplacementTarget(id: peer.id, kind: expected)
        let missingTarget = QuotaReplacementTarget(id: UUID(), kind: expected)
        XCTAssertEqual(self.replacementAvailability(hiddenTarget, in: quota), .hidden)
        XCTAssertEqual(self.replacementAvailability(peerTarget, in: quota), .available)
        XCTAssertEqual(self.replacementAvailability(missingTarget, in: quota), .unavailable)
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-new")
        XCTAssertNil(
            quota.connect(
                .api(QuotaAPIBinding(kind: .kimiChina, key: key)),
                replacing: hidden.id
            )
        )
        XCTAssertFalse(quota.setup.isConnecting)
        XCTAssertEqual(quota.connections.count, 2)
        XCTAssertTrue(quota.setSubscriptionVisible(false, token: peer.subscriptionID))
        XCTAssertEqual(self.replacementAvailability(peerTarget, in: quota), .hidden)
        let peerKey = try QuotaAPIKey(id: UUID(), value: "fixture-peer")
        XCTAssertNil(
            quota.connect(
                .api(QuotaAPIBinding(kind: .kimiChina, key: peerKey)),
                replacing: peer.id
            )
        )
        XCTAssertEqual(quota.connections.count, 2)
        XCTAssertTrue(quota.setSubscriptionVisible(true, token: peer.subscriptionID))
        XCTAssertEqual(self.replacementAvailability(peerTarget, in: quota), .available)
        XCTAssertTrue(quota.setSubscriptionVisible(true, token: hidden.subscriptionID))
        XCTAssertEqual(self.replacementAvailability(hiddenTarget, in: quota), .available)
    }

    func testHiddenReplacementSettingsIndicateShowFirst() throws {
        let fixture = try self.makeHiddenPeerFixture()
        defer { fixture.close() }
        let quota = fixture.quota
        let hiddenToken = try XCTUnwrap(
            quota.subscriptionSettingsEntries.first(where: \.isHidden)
        ).id
        let peerID = try XCTUnwrap(
            quota.connections.values.first { state in state.subscriptionID != hiddenToken }?.id
        )
        let hiddenID = try XCTUnwrap(
            quota.connections.values.first { state in state.subscriptionID == hiddenToken }?.id
        )
        let target = QuotaReplacementTarget(id: hiddenID, kind: .api(.kimiChina))
        let harness = StatisticsTestHarness()
        let settings = harness.frames(
            QuotaSettingsView(quota: quota),
            width: 400,
            height: 1_600
        )
        XCTAssertNotNil(settings["quota-replace-hidden-\(hiddenID)"])
        XCTAssertNil(settings["quota-replace-hidden-\(peerID)"])
        let form = harness.frames(
            QuotaAPISettingsView(quota: quota, replacement: .constant(target)),
            width: 400,
            height: 1_000
        )
        XCTAssertNotNil(form["quota-replacement-hidden"])
    }
}
