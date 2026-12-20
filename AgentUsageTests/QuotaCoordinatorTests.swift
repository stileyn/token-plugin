import XCTest

@MainActor
final class QuotaCoordinatorTests: XCTestCase {
    func testChangedVerifiedBindingDisablesAndRejectsLateOldData() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        XCTAssertTrue(fixture.quota.setEnabled(true, id: id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let previous = try XCTUnwrap(fixture.quota.connections[id]?.connection)
        let changed = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "second",
            workspaceID: nil
        )
        let connection = QuotaConnection(
            id: id,
            name: previous.name,
            disclosure: previous.disclosure,
            fallback: previous.fallback,
            expectedIdentity: previous.expectedIdentity,
            verifiedIdentity: changed,
            clientBinding: nil
        )
        XCTAssertFalse(fixture.quota.restore(connection))
        XCTAssertEqual(fixture.quota.connections[id]?.isEnabled, false)
        let old = try fixture.reading(id, used: 50, plan: "Old fixture plan")
        await fixture.gate.complete(id, result: .success(old))
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.windows.isEmpty, true)
        XCTAssertNil(fixture.quota.connections[id]?.plan)
        XCTAssertFalse(fixture.quota.setEnabled(true, id: id))
    }

    func testAuthenticationFailureRequiresANewVerifiedLifetime() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        fixture.quota.setEnabled(true, id: id)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        await fixture.gate.complete(id, result: .failure(.authenticationRequired))
        try await fixture.settle()
        XCTAssertFalse(fixture.quota.setEnabled(true, id: id))
        XCTAssertEqual(fixture.quota.connections[id]?.statusText, "Connection required")
    }

    func testDefaultOffAndIndependentConcurrentConnections() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let first = try fixture.connect("first")
        let second = try fixture.connect("second")
        XCTAssertFalse(fixture.quota.refresh())
        XCTAssertTrue(fixture.quota.setEnabled(true, id: first))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        XCTAssertFalse(fixture.quota.refresh())
        XCTAssertTrue(fixture.quota.setEnabled(true, id: second))
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        await fixture.gate.complete(
            second,
            result: .success(try fixture.reading(second, used: 0.1, plan: nil))
        )
        while fixture.quota.connections[second]?.status == .checking {
            guard ContinuousClock.now < fixture.context.deadline else {
                throw LocalHistoryTestSetupError.timeout
            }
            try await Task.sleep(for: .milliseconds(1))
        }
        XCTAssertEqual(fixture.quota.connections[second]?.windows.first?.usedPercent, 0.1)
        XCTAssertTrue(fixture.quota.isRefreshing)
        await fixture.gate.complete(
            first,
            result: .success(try fixture.reading(first, used: 25, plan: nil))
        )
        try await fixture.settle()
        let calls = await fixture.gate.calls
        XCTAssertEqual(calls.count, 2)
    }

    func testTimeoutRetiresImmediatelyAndQueuesOnlyOneAfterDrain() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        fixture.quota.setEnabled(true, id: id)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        try await fixture.clock.wait(
            for: QuotaRefreshPolicy.standard.timeout,
            deadline: fixture.context.deadline
        )
        await fixture.advance(QuotaRefreshPolicy.standard.timeout)
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.status, .failed(.timedOut))
        await fixture.advance(QuotaRefreshPolicy.standard.retryDelay)
        XCTAssertFalse(fixture.quota.refresh())
        XCTAssertFalse(fixture.quota.refresh())
        let calls = await fixture.gate.calls
        XCTAssertEqual(calls.count, 1)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 90, plan: "Old fixture plan"))
        )
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        XCTAssertNil(fixture.quota.connections[id]?.plan)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 5, plan: nil))
        )
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.usedPercent, 5)
    }
}
