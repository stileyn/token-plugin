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
final class LocalProviderAliasSettingsTests: XCTestCase {
    func testAliasApplyUpdateRemoveRestartAndInvalidInputKeepCanonicalTotals() async throws {
        self.executionTimeAllowance = LocalHistoryTestContext.timeoutSeconds
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let fixture = try SQLiteUsageFixture()
        let date = context.now
        let records = try [
            LocalRecordFixture(id: "built-in", date: date, provider: "commandcode").record(),
            LocalRecordFixture(id: "custom-a", date: date, provider: "private-route").record(),
            LocalRecordFixture(
                id: "custom-b", date: date, provider: "private-route", model: "model-b"
            ).record(),
            LocalRecordFixture(id: "go", date: date, provider: "opencode-go").record(),
        ]
        let reads = LocalAliasReadCounter()
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            _ = await reads.increment()
            return try LocalUsageFixtures.storeRead(records, roots: urls, issues: [])
        }
        let history = context.coordinator(reader: reader)
        defer {
            context.removeSources(history, kind: .openCode)
            context.removeSources(history, kind: .codex)
            context.removeSources(history, kind: .kimiCode)
        }
        await history.add(fixture.url, kind: .openCode)?.value
        let initialReadCount = await reads.count
        XCTAssertEqual(initialReadCount, 1)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 480)
        XCTAssertEqual(history.snapshot.periods.today.requests, 4)
        XCTAssertEqual(self.provider("Command Code", history)?.tokens, 120)
        XCTAssertEqual(self.provider("Unassigned provider · private-route", history)?.tokens, 240)
        XCTAssertEqual(self.provider("OpenCode Go", history)?.tokens, 120)

        let applied = try history.saveProviderAlias(
            identifier: "private-route",
            provider: .commandCode
        )
        XCTAssertNotNil(applied)
        await applied?.value
        let afterApplyReadCount = await reads.count
        XCTAssertEqual(afterApplyReadCount, 1)
        let expectedAlias = try LocalProviderAlias(
            identifier: "private-route",
            provider: .commandCode
        )
        XCTAssertEqual(history.customProviderAliases, [expectedAlias])
        XCTAssertEqual(history.snapshot.periods.today.tokens, 480)
        XCTAssertEqual(history.snapshot.periods.today.requests, 4)
        XCTAssertEqual(self.provider("Command Code", history)?.tokens, 360)
        XCTAssertEqual(self.provider("Command Code", history)?.requests, 3)
        XCTAssertEqual(self.provider("OpenCode Go", history)?.tokens, 120)
        XCTAssertNil(self.provider("Unassigned provider · private-route", history))
        XCTAssertEqual(history.snapshot.periods.today.providers.count, 2)
        XCTAssertEqual(history.snapshot.periods.today.rows.reduce(0) { $0 + $1.tokens }, 480)
        XCTAssertEqual(history.snapshot.periods.today.providers.reduce(0) { $0 + $1.tokens }, 480)
        XCTAssertEqual(
            history.snapshot.periods.today.rows.filter { $0.route == "Command Code via OpenCode" }
                .reduce(0) { $0 + $1.tokens },
            360
        )

        let stored = try XCTUnwrap(
            context.defaults.data(forKey: LocalSourcePreferences.providerAliasesKey)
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
                context.defaults.data(forKey: LocalSourcePreferences.providerAliasesKey),
                stored
            )
            XCTAssertEqual(history.customProviderAliases.count, 1)
        }

        let updated = try history.saveProviderAlias(
            identifier: "private-route", provider: .openCodeGo)
        await updated?.value
        XCTAssertEqual(self.provider("OpenCode Go", history)?.tokens, 360)
        XCTAssertEqual(self.provider("Command Code", history)?.tokens, 120)
        let reverted = try history.saveProviderAlias(
            identifier: "private-route",
            provider: .commandCode
        )
        await reverted?.value

        let restartedReads = LocalAliasReadCounter()
        let restartedReader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            _ = await restartedReads.increment()
            return try LocalUsageFixtures.storeRead(records, roots: urls, issues: [])
        }
        let restarted = context.coordinator(reader: restartedReader)
        XCTAssertNil(restarted.providerAliasIssue)
        XCTAssertEqual(restarted.customProviderAliases, history.customProviderAliases)
        await restarted.refresh()?.value
        XCTAssertEqual(self.provider("Command Code", restarted)?.tokens, 360)
        XCTAssertEqual(self.provider("OpenCode Go", restarted)?.tokens, 120)
        XCTAssertEqual(restarted.snapshot.periods.today.tokens, 480)
        XCTAssertEqual(self.provider("Unassigned provider · private-route", restarted), nil)

        let quota = QuotaLayoutTestSupport.coordinator(context)
        let model = DashboardModel(history: history, quota: quota)
        XCTAssertTrue(quota.connections.isEmpty)
        XCTAssertTrue(model.snapshot.providers.isEmpty)
        XCTAssertEqual(model.snapshot.periods.today.providers.first?.name, "Command Code")
        let storedKeys =
            context.defaults.persistentDomain(forName: context.name).map {
                Array($0.keys)
            } ?? []
        XCTAssertFalse(storedKeys.contains { $0.hasPrefix("quota.limits.") })
        XCTAssertFalse(storedKeys.contains { $0.hasPrefix("quota.reports.") })

        let removed = try history.removeProviderAlias(identifier: "private-route")
        XCTAssertNotNil(removed)
        await removed?.value
        XCTAssertTrue(history.customProviderAliases.isEmpty)
        let afterRemoveReadCount = await reads.count
        XCTAssertEqual(afterRemoveReadCount, 1)
        XCTAssertEqual(self.provider("Command Code", history)?.tokens, 120)
        XCTAssertEqual(self.provider("Unassigned provider · private-route", history)?.tokens, 240)
        XCTAssertEqual(self.provider("OpenCode Go", history)?.tokens, 120)
        XCTAssertEqual(history.snapshot.periods.today.tokens, 480)
        XCTAssertEqual(history.snapshot.periods.today.requests, 4)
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
            try history.saveProviderAlias(identifier: "private-route", provider: .commandCode)
        ) { error in
            XCTAssertEqual(error as? LocalProviderAliasError, .invalidStorage)
        }
        XCTAssertEqual(
            context.defaults.data(forKey: LocalSourcePreferences.providerAliasesKey),
            corrupt
        )
        XCTAssertNil(history.resetProviderAliases())
        XCTAssertNil(history.providerAliasIssue)
        XCTAssertNil(context.defaults.object(forKey: LocalSourcePreferences.providerAliasesKey))
        XCTAssertEqual(context.defaults.string(forKey: "unrelated"), "preserved")
        XCTAssertNoThrow(
            try history.saveProviderAlias(identifier: "private-route", provider: .commandCode)
        )
        XCTAssertEqual(history.customProviderAliases.count, 1)
    }

    private func provider(
        _ name: String,
        _ history: LocalHistoryCoordinator
    ) -> ProviderPeriodUsage? {
        history.snapshot.periods.today.providers.first { $0.name == name }
    }
}
