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
}
