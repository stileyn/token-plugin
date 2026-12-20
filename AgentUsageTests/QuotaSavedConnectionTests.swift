import Foundation
import XCTest

@MainActor
final class QuotaSavedConnectionTests: XCTestCase {
    func testSavedConnectUsesExactItem() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let entry = QuotaSavedKey(
            id: key.id,
            kind: .commandCode,
            creation: UUID(),
            cleanupOnly: false
        )
        try QuotaConsentPreferences(defaults: fixture.context.defaults).saveKey(entry)
        await fixture.secrets.seed(key, entry: entry)
        let task = try XCTUnwrap(fixture.quota.connect(.saved(entry), replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
        let prepared = try preparedAPI(key: key, now: fixture.context.now)
        await fixture.gate.completeSetup(0, result: .success(prepared))
        await task.value
        XCTAssertEqual(fixture.quota.connections.count, 1)
        XCTAssertEqual(fixture.quota.connections.values.first?.savedKey, entry)
    }

    func testReplacedOrCleanupOnlyDescriptorCannotPublishSavedConnect() async throws {
        for mode in ["replaced", "cleanup"] {
            let fixture = try QuotaTestFixture()
            defer { fixture.close() }
            let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
            let entry = QuotaSavedKey(
                id: key.id,
                kind: .commandCode,
                creation: UUID(),
                cleanupOnly: false
            )
            let preferences = QuotaConsentPreferences(defaults: fixture.context.defaults)
            try preferences.saveKey(entry)
            await fixture.secrets.seed(key, entry: entry)
            let task = try XCTUnwrap(fixture.quota.connect(.saved(entry), replacing: nil))
            try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
            if mode == "replaced" {
                try preferences.removeKey(entry)
                try preferences.saveKey(
                    QuotaSavedKey(
                        id: entry.id,
                        kind: entry.kind,
                        creation: UUID(),
                        cleanupOnly: false
                    )
                )
            } else {
                try preferences.saveKey(entry.cleanupIntent)
            }
            let prepared = try preparedAPI(key: key, now: fixture.context.now)
            await fixture.gate.completeSetup(0, result: .success(prepared))
            await task.value
            XCTAssertTrue(fixture.quota.connections.isEmpty)
        }
    }

    func testUnrelatedCreationForgetDoesNotCancelPendingConnect() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let key = try QuotaAPIKey(id: UUID(), value: "fixture-key")
        let entry = QuotaSavedKey(
            id: key.id,
            kind: .commandCode,
            creation: UUID(),
            cleanupOnly: false
        )
        let other = QuotaSavedKey(
            id: key.id,
            kind: .commandCode,
            creation: UUID(),
            cleanupOnly: false
        )
        try QuotaConsentPreferences(defaults: fixture.context.defaults).saveKey(entry)
        await fixture.secrets.seed(key, entry: entry)
        let task = try XCTUnwrap(fixture.quota.connect(.saved(entry), replacing: nil))
        try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
        XCTAssertNil(fixture.quota.forgetKey(other))
        let prepared = try preparedAPI(key: key, now: fixture.context.now)
        await fixture.gate.completeSetup(0, result: .success(prepared))
        await task.value
        XCTAssertEqual(fixture.quota.connections.count, 1)
    }
}
