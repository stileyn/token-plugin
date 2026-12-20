import Foundation
import XCTest

@MainActor
final class QuotaWakeResetTests: XCTestCase {
    func testWakeAtResetKeepsPendingUntilAnAuthoritativePostResetRead() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        fixture.quota.setEnabled(true, id: id)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let base = try fixture.reading(id, used: 25, plan: nil)
        let reset = fixture.context.now.addingTimeInterval(10)
        let window = try QuotaReadingWindow(
            id: "week",
            name: "Weekly",
            usedPercent: 25,
            isBlocked: true,
            resetAt: reset,
            resetRule: "Weekly"
        )
        let initial = QuotaReading(
            identity: base.identity,
            plan: nil,
            windows: [window],
            observedAt: base.observedAt,
            isComplete: true
        )
        await fixture.gate.complete(id, result: .success(initial))
        try await fixture.settle()
        await fixture.advance(.seconds(9))
        fixture.quota.didWake()
        fixture.quota.didWake()
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        await fixture.advance(.seconds(1))
        fixture.quota.didWake()
        XCTAssertNil(fixture.quota.connections[id]?.windows.first?.usedPercent)
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.isBlocked, false)
        let preReset = QuotaReading(
            identity: base.identity,
            plan: nil,
            windows: [],
            observedAt: fixture.context.now,
            isComplete: true
        )
        await fixture.gate.complete(id, result: .success(preReset))
        try await fixture.gate.wait(for: 3, deadline: fixture.context.deadline)
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.pendingCutoff, reset)
        await fixture.gate.complete(id, result: .success(preReset))
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.windows.isEmpty, true)
    }

    func testWakeDuringBackoffPersistsExpiryAcrossClockCorrection() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        XCTAssertTrue(fixture.quota.setEnabled(true, id: id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let base = try fixture.reading(id, used: 70, plan: nil)
        let reset = fixture.context.now.addingTimeInterval(10)
        let window = try QuotaReadingWindow(
            id: "week",
            name: "Weekly",
            usedPercent: 70,
            isBlocked: false,
            resetAt: reset,
            resetRule: "Weekly"
        )
        let initial = QuotaReading(
            identity: base.identity,
            plan: nil,
            windows: [window],
            observedAt: base.observedAt,
            isComplete: true
        )
        await fixture.gate.complete(id, result: .success(initial))
        try await fixture.settle()
        XCTAssertTrue(fixture.quota.refresh(id))
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        let retryAt = fixture.context.now.addingTimeInterval(600)
        await fixture.gate.complete(id, result: .failure(.rateLimited(retryAt: retryAt)))
        try await fixture.settle()
        let beforeWake = await fixture.gate.calls.count
        fixture.context.now += 11
        fixture.quota.didWake()
        let expired = try XCTUnwrap(fixture.quota.connections[id]?.windows.first)
        XCTAssertEqual(expired.pendingCutoff, reset)
        XCTAssertNil(expired.usedPercent)
        XCTAssertEqual(fixture.quota.connections[id]?.retryAt, retryAt)
        let readsAfterWake = await fixture.gate.calls.count
        XCTAssertEqual(readsAfterWake, beforeWake)
        fixture.context.now -= 2
        let presentation = expired.presentation(
            now: fixture.context.now,
            calendar: .current,
            locale: .current
        )
        XCTAssertNil(presentation.usedPercent)
        let readsAfterCorrection = await fixture.gate.calls.count
        XCTAssertEqual(readsAfterCorrection, beforeWake)
    }
}
