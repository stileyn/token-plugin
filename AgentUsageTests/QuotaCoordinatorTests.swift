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
            binding: nil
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
    func testTeardownCancelsPendingPreparationWithoutRetainingOwner() async throws {
        let client = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: client.directory) }
        var fixture: QuotaTestFixture? = try QuotaTestFixture()
        let gate = try XCTUnwrap(fixture?.gate)
        let context = try XCTUnwrap(fixture?.context)
        let clock = try XCTUnwrap(fixture?.clock)
        defer {
            context.clean()
            Task {
                await gate.finish()
                await clock.finish()
            }
        }
        let instant = context.now
        let reader = QuotaCLIReader(policy: .standard, processPolicy: .standard) { instant }
        let prepared = try await reader.prepare(client.executable, kind: .codex)
        weak let owner = fixture?.quota
        let task = try XCTUnwrap(
            fixture?.quota.connect(
                .client(.init(url: client.executable, kind: .codex)),
                replacing: nil
            )
        )
        try await gate.waitForSetup(1, deadline: context.deadline)
        fixture = nil
        XCTAssertNil(owner)
        XCTAssertTrue(task.isCancelled)
        await gate.completeSetup(0, result: .success(prepared))
        await task.value
        let reads = await gate.calls
        XCTAssertTrue(reads.isEmpty)
    }

    func testSetupCrossingResetSchedulesExactlyOneQualifiedFollowUpWhileClosed() async throws {
        let client = try QuotaCLITestContext("synthetic-codex")
        defer { try? FileManager.default.removeItem(at: client.directory) }
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let instant = fixture.context.now
        let reader = QuotaCLIReader(policy: .standard, processPolicy: .standard) { instant }
        let prepared = try await reader.prepare(client.executable, kind: .codex)
        let cutoff = fixture.context.now.addingTimeInterval(1)
        let expired = try QuotaReadingWindow(
            id: "week",
            name: "Session",
            usedPercent: 89,
            isBlocked: true,
            resetAt: cutoff,
            resetRule: "Explicit reset"
        )
        let oldReading = QuotaReading(
            identity: prepared.reading.identity,
            plan: "Synthetic",
            windows: [expired],
            observedAt: fixture.context.now,
            isComplete: true
        )
        let setup = try XCTUnwrap(
            fixture.quota.connect(
                .client(.init(url: client.executable, kind: .codex)),
                replacing: nil
            )
        )
        try await fixture.gate.waitForSetup(1, deadline: fixture.context.deadline)
        fixture.context.now += 2
        await fixture.gate.completeSetup(
            0,
            result: .success(QuotaPrepared(binding: prepared.binding, reading: oldReading))
        )
        await setup.value
        let id = try XCTUnwrap(fixture.quota.connections.keys.first)
        XCTAssertNil(fixture.quota.connections[id]?.windows.first?.usedPercent)
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.isBlocked, false)
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.pendingCutoff, cutoff)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let reading = try fixture.reading(id, used: 2, plan: "Synthetic")
        await fixture.gate.complete(id, result: .success(reading))
        try await fixture.settle()
        XCTAssertEqual(fixture.quota.connections[id]?.windows.first?.usedPercent, 2)
        XCTAssertNil(fixture.quota.connections[id]?.windows.first?.pendingCutoff)
        let calls = await fixture.gate.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertFalse(fixture.quota.isRefreshing)
    }

    func testRestoringChangedIdentityAfterSuccessRetiresReadingAndLateResult() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        XCTAssertTrue(fixture.quota.setEnabled(true, id: id))
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        let initial = try fixture.reading(id, used: 25, plan: "Old fixture plan")
        await fixture.gate.complete(id, result: .success(initial))
        try await fixture.settle()
        let previous = try XCTUnwrap(fixture.quota.connections[id])
        XCTAssertNotNil(previous.plan)
        XCTAssertNotNil(previous.lastSuccessfulCheck)
        XCTAssertTrue(fixture.quota.refresh(id))
        try await fixture.gate.wait(for: 2, deadline: fixture.context.deadline)
        let changed = try QuotaIdentity(
            providerID: "synthetic",
            accountID: "changed",
            workspaceID: nil
        )
        let proposed = QuotaConnection(
            id: id,
            name: previous.connection.name,
            disclosure: previous.connection.disclosure,
            fallback: previous.connection.fallback,
            expectedIdentity: previous.connection.expectedIdentity,
            verifiedIdentity: changed,
            binding: nil
        )
        XCTAssertFalse(fixture.quota.restore(proposed))
        let restored = try XCTUnwrap(fixture.quota.connections[id])
        XCTAssertTrue(restored.windows.isEmpty)
        XCTAssertNil(restored.plan)
        XCTAssertNil(restored.lastSuccess)
        XCTAssertNil(restored.lastSuccessfulCheck)
        XCTAssertNotEqual(restored.generation, previous.generation)
        XCTAssertFalse(restored.isEnabled)
        let late = try fixture.reading(id, used: 50, plan: "Late old fixture plan")
        await fixture.gate.complete(id, result: .success(late))
        try await fixture.settle()
        XCTAssertNil(fixture.quota.connections[id]?.plan)
        XCTAssertEqual(fixture.quota.connections[id]?.windows.isEmpty, true)
        XCTAssertNil(fixture.quota.connections[id]?.lastSuccessfulCheck)
    }
}
