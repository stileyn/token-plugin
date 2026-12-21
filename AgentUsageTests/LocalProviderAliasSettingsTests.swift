import Combine
import Foundation
import XCTest

private actor LocalAliasReadCounter {
    private(set) var count = 0

    func increment() -> Int {
        self.count += 1
        return self.count
    }
}

@MainActor
private final class LocalAliasHarness {
    let context: LocalHistoryTestContext
    let fixture: SQLiteUsageFixture
    let records: [LocalUsageRecord]
    let reads: LocalAliasReadCounter
    let history: LocalHistoryCoordinator

    init() throws {
        let testContext = try LocalHistoryTestContext()
        let databaseFixture = try SQLiteUsageFixture()
        let date = testContext.now
        let usageRecords = try [
            LocalRecordFixture(id: "built-in", date: date, provider: "commandcode").record(),
            LocalRecordFixture(id: "custom-a", date: date, provider: "private-route").record(),
            LocalRecordFixture(
                id: "custom-b", date: date, provider: "private-route", model: "model-b"
            ).record(),
            LocalRecordFixture(id: "go", date: date, provider: "opencode-go").record(),
        ]
        let readCounter = LocalAliasReadCounter()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            _ = await readCounter.increment()
            return try LocalUsageFixtures.storeRead(usageRecords, roots: urls, issues: [])
        }
        self.context = testContext
        self.fixture = databaseFixture
        self.records = usageRecords
        self.reads = readCounter
        self.history = testContext.coordinator(reader: reader)
    }

    func addSource() async {
        await self.history.add(self.fixture.url, kind: .openCode)?.value
    }

    func clean() {
        self.context.removeSources(self.history, kind: .openCode)
        self.context.clean()
    }
}

@MainActor
final class LocalProviderAliasSettingsTests: XCTestCase {
    func testAliasApplyAndInvalidInputKeepCanonicalTotals() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let harness = try LocalAliasHarness()
        defer { harness.clean() }
        await harness.addSource()
        await self.verifyInitialAndApplied(harness)
        try self.verifyInvalidInput(harness)
    }

    func testAliasUpdateRestartRemoveAndNoQuotaSideEffects() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let harness = try LocalAliasHarness()
        defer { harness.clean() }
        await harness.addSource()
        let first = try harness.history.saveProviderAlias(
            identifier: "private-route",
            provider: .commandCode,
        )
        await first?.value
        await self.verifyUpdateAndRevert(harness)
        await self.verifyRestart(harness)
        self.verifyNoQuotaSideEffects(harness)
        try await self.verifyRemoval(harness)
    }

    func testCorruptAliasPreferencesStayBlockedUntilExplicitReset() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let corrupt = Data("not alias preferences".utf8)
        context.defaults.set(corrupt, forKey: LocalSourcePreferences.providerAliasesKey)
        context.defaults.set("preserved", forKey: "unrelated")
        let history = context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        XCTAssertNotNil(history.providerAliasIssue)
        XCTAssertTrue(history.customProviderAliases.isEmpty)
        XCTAssertThrowsError(
            try history.saveProviderAlias(
                identifier: "private-route",
                provider: .commandCode,
            )
        ) { caught in
            XCTAssertEqual(caught as? LocalProviderAliasError, .invalidStorage)
        }
        XCTAssertEqual(
            context.defaults.data(forKey: LocalSourcePreferences.providerAliasesKey),
            corrupt
        )
        var changes = 0
        let observation = history.objectWillChange.sink { changes += 1 }
        defer { observation.cancel() }
        XCTAssertNil(history.resetProviderAliases())
        XCTAssertNil(history.providerAliasIssue)
        XCTAssertGreaterThan(changes, 0)
        XCTAssertNil(context.defaults.object(forKey: LocalSourcePreferences.providerAliasesKey))
        XCTAssertEqual(context.defaults.string(forKey: "unrelated"), "preserved")
        XCTAssertNoThrow(
            try history.saveProviderAlias(
                identifier: "private-route",
                provider: .commandCode,
            )
        )
        XCTAssertEqual(history.customProviderAliases.count, 1)
    }

    private func verifyInitialAndApplied(_ harness: LocalAliasHarness) async {
        let history = harness.history
        let initialReadCount = await harness.reads.count
        XCTAssertEqual(initialReadCount, 1)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 480)
        XCTAssertEqual(history.snapshot.periods.today.requests, 4)
        XCTAssertEqual(self.provider("Command Code", history)?.tokens, 120)
        XCTAssertEqual(self.provider("Unassigned provider · private-route", history)?.tokens, 240)
        XCTAssertEqual(self.provider("OpenCode Go", history)?.tokens, 120)
        let applied = try? history.saveProviderAlias(
            identifier: "private-route",
            provider: .commandCode
        )
        await applied?.value
        XCTAssertNotNil(applied)
        let afterApplyReadCount = await harness.reads.count
        XCTAssertEqual(afterApplyReadCount, 1)
        XCTAssertEqual(history.customProviderAliases.map(\.identifier), ["private-route"])
        XCTAssertEqual(history.snapshot.periods.today.tokens, 480)
        XCTAssertEqual(history.snapshot.periods.today.requests, 4)
        XCTAssertEqual(self.provider("Command Code", history)?.tokens, 360)
        XCTAssertEqual(self.provider("Command Code", history)?.requests, 3)
        XCTAssertEqual(self.provider("OpenCode Go", history)?.tokens, 120)
        XCTAssertNil(self.provider("Unassigned provider · private-route", history))
        XCTAssertEqual(history.snapshot.periods.today.providers.count, 2)
        XCTAssertEqual(history.snapshot.periods.today.rows.reduce(0) { $0 + $1.tokens }, 480)
        XCTAssertEqual(
            history.snapshot.periods.today.rows.filter { $0.route == "Command Code via OpenCode" }
                .reduce(0) { $0 + $1.tokens },
            360
        )
    }

    private func verifyInvalidInput(_ harness: LocalAliasHarness) throws {
        let history = harness.history
        let stored = try XCTUnwrap(
            harness.context.defaults.data(forKey: LocalSourcePreferences.providerAliasesKey)
        )
        for (identifier, provider, error) in [
            ("", LocalProvider.openCodeGo, LocalProviderAliasError.emptyIdentifier),
            ("opencode-go", LocalProvider.commandCode, LocalProviderAliasError.builtInIdentifier),
            ("bad id", LocalProvider.commandCode, LocalProviderAliasError.invalidIdentifier),
            (
                "private-route",
                LocalProvider(id: "missing", name: "Missing"),
                LocalProviderAliasError.invalidTarget
            ),
        ] {
            XCTAssertThrowsError(
                try history.saveProviderAlias(identifier: identifier, provider: provider)
            ) { caught in
                XCTAssertEqual(caught as? LocalProviderAliasError, error)
            }
            XCTAssertEqual(
                harness.context.defaults.data(forKey: LocalSourcePreferences.providerAliasesKey),
                stored
            )
            XCTAssertEqual(history.customProviderAliases.count, 1)
        }
    }

    private func verifyUpdateAndRevert(_ harness: LocalAliasHarness) async {
        let history = harness.history
        let updated = try? history.saveProviderAlias(
            identifier: "private-route",
            provider: .openCodeGo,
        )
        await updated?.value
        XCTAssertEqual(self.provider("OpenCode Go", history)?.tokens, 360)
        XCTAssertEqual(self.provider("Command Code", history)?.tokens, 120)
        let reverted = try? history.saveProviderAlias(
            identifier: "private-route",
            provider: .commandCode,
        )
        await reverted?.value
    }

    private func verifyRestart(_ harness: LocalAliasHarness) async {
        let restartedReads = LocalAliasReadCounter()
        let restartedReader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            _ = await restartedReads.increment()
            return try LocalUsageFixtures.storeRead(harness.records, roots: urls, issues: [])
        }
        let restarted = harness.context.coordinator(reader: restartedReader)
        XCTAssertNil(restarted.providerAliasIssue)
        XCTAssertEqual(restarted.customProviderAliases, harness.history.customProviderAliases)
        await restarted.refresh()?.value
        XCTAssertEqual(self.provider("Command Code", restarted)?.tokens, 360)
        XCTAssertEqual(self.provider("OpenCode Go", restarted)?.tokens, 120)
        XCTAssertEqual(restarted.snapshot.periods.today.tokens, 480)
        XCTAssertNil(self.provider("Unassigned provider · private-route", restarted))
        harness.context.removeSources(restarted, kind: .openCode)
    }

    private func verifyNoQuotaSideEffects(_ harness: LocalAliasHarness) {
        let quota = QuotaLayoutTestSupport.coordinator(harness.context)
        let model = DashboardModel(history: harness.history, quota: quota)
        XCTAssertTrue(quota.connections.isEmpty)
        XCTAssertTrue(model.snapshot.providers.isEmpty)
        XCTAssertEqual(model.snapshot.periods.today.providers.first?.name, "Command Code")
        let domain = harness.context.defaults.persistentDomain(forName: harness.context.name) ?? [:]
        let storedKeys = Array(domain.keys)
        XCTAssertFalse(storedKeys.contains { $0.hasPrefix("quota.limits.") })
        XCTAssertFalse(storedKeys.contains { $0.hasPrefix("quota.reports.") })
    }

    private func verifyRemoval(_ harness: LocalAliasHarness) async throws {
        let history = harness.history
        let removed = try history.removeProviderAlias(identifier: "private-route")
        XCTAssertNotNil(removed)
        await removed?.value
        XCTAssertTrue(history.customProviderAliases.isEmpty)
        let afterRemoveReadCount = await harness.reads.count
        XCTAssertEqual(afterRemoveReadCount, 1)
        XCTAssertEqual(self.provider("Command Code", history)?.tokens, 120)
        XCTAssertEqual(self.provider("Unassigned provider · private-route", history)?.tokens, 240)
        XCTAssertEqual(self.provider("OpenCode Go", history)?.tokens, 120)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 480)
        XCTAssertEqual(history.snapshot.periods.today.requests, 4)
    }

    func testAliasReconcilesDuringDuplicateAdd() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let harness = try LocalAliasHarness()
        defer { harness.clean() }
        await harness.addSource()
        let history = harness.history
        let task = try XCTUnwrap(history.add(harness.fixture.url, kind: .openCode))
        let pending = try history.saveProviderAlias(
            identifier: "private-route",
            provider: .commandCode
        )
        await task.value
        await pending?.value
        try await harness.context.settle(history)
        await self.assertReconciledAlias(harness)
    }

    func testAliasReconcilesDuringFailedAdd() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let harness = try LocalAliasHarness()
        defer { harness.clean() }
        await harness.addSource()
        let history = harness.history
        let pending = try XCTUnwrap(
            history.prepare(kind: .openCode) {
                throw LocalDiscoveryIssue.changed
            }
        )
        let saved = try history.saveProviderAlias(
            identifier: "private-route",
            provider: .commandCode
        )
        await pending.value
        await saved?.value
        try await harness.context.settle(history)
        await self.assertReconciledAlias(harness)
    }

    func testAliasReconcilesAfterSelectionInterruptsProjection() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let harness = try LocalAliasHarness()
        defer { harness.clean() }
        await harness.addSource()
        let history = harness.history
        let projection = try history.saveProviderAlias(
            identifier: "private-route",
            provider: .commandCode
        )
        let duplicate = try XCTUnwrap(history.add(harness.fixture.url, kind: .openCode))
        await duplicate.value
        await projection?.value
        try await harness.context.settle(history)
        await self.assertReconciledAlias(harness)
    }

    private func assertReconciledAlias(_ harness: LocalAliasHarness) async {
        let history = harness.history
        XCTAssertEqual(history.selectedStores(.openCode).count, 1)
        XCTAssertEqual(history.customProviderAliases.first?.provider, .commandCode)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 480)
        XCTAssertEqual(self.provider("Command Code", history)?.tokens, 360)
        let reads = await harness.reads.count
        XCTAssertEqual(reads, 1)
    }

    private func provider(
        _ name: String,
        _ history: LocalHistoryCoordinator
    ) -> ProviderPeriodUsage? {
        history.snapshot.periods.today.providers.first { $0.name == name }
    }
}
