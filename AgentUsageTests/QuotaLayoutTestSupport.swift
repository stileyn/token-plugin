import Foundation
import XCTest

@MainActor
enum QuotaLayoutTestSupport {
    private enum Metrics {
        static let hour: TimeInterval = 3_600
        static let sessionUsed = 20.0
        static let weeklyUsed = 40.0
        static let monthlyUsed = 25.0
        static let readCount = 2
        static let kimiUsed = 30.0
        static let waitMilliseconds = 1
    }

    static func apiConnection(kind: QuotaAPIKind, account: String) throws -> QuotaConnection {
        try self.apiConnection(kind: kind, account: account, keyID: UUID())
    }

    static func apiConnection(
        kind: QuotaAPIKind,
        account: String,
        keyID: UUID
    ) throws -> QuotaConnection {
        let key = try QuotaAPIKey(id: keyID, value: "fixture-key")
        let apiBinding = QuotaAPIBinding(kind: kind, key: key)
        let binding = QuotaBinding.api(apiBinding)
        let identity = try QuotaIdentity(
            providerID: binding.providerID,
            accountID: account,
            workspaceID: nil
        )
        return QuotaConnection(
            id: UUID(),
            name: binding.name,
            disclosure: binding.disclosure,
            fallback: binding.fallback,
            expectedIdentity: identity,
            verifiedIdentity: identity,
            binding: binding
        )
    }

    static func clientConnection(
        kind: QuotaClientKind,
        executable: TrustedQuotaExecutable,
        account: String
    ) throws -> QuotaConnection {
        let client = QuotaCLIBinding(
            kind: kind,
            executable: executable,
            directory: try QuotaClientDirectory(),
            serviceID: nil
        )
        let binding = QuotaBinding.client(client)
        let identity = try QuotaIdentity(
            providerID: binding.providerID,
            accountID: account,
            workspaceID: "fixture-space"
        )
        return QuotaConnection(
            id: UUID(),
            name: binding.name,
            disclosure: binding.disclosure,
            fallback: binding.fallback,
            expectedIdentity: identity,
            verifiedIdentity: identity,
            binding: binding
        )
    }

    static func token(_ connection: QuotaConnection) throws -> String {
        try XCTUnwrap(QuotaSubscriptionID(connection: connection)).token
    }

    static func window(
        id: String,
        name: String,
        used: Double,
        now: Date,
        resetRule: String
    ) throws -> QuotaReadingWindow {
        try QuotaReadingWindow(
            id: id,
            name: name,
            usedPercent: used,
            isBlocked: false,
            resetAt: now.addingTimeInterval(Metrics.hour),
            resetRule: resetRule
        )
    }

    static func singleReading(
        _ connection: QuotaConnection,
        plan: String?,
        name: String,
        used: Double,
        now: Date
    ) throws -> QuotaReading {
        QuotaReading(
            identity: try XCTUnwrap(connection.expectedIdentity),
            plan: plan,
            windows: [
                try self.window(
                    id: "monthly",
                    name: name,
                    used: used,
                    now: now,
                    resetRule: name
                )
            ],
            observedAt: now,
            isComplete: true
        )
    }

    static func goatReading(
        _ connection: QuotaConnection,
        now: Date
    ) throws -> QuotaReading {
        QuotaReading(
            identity: try XCTUnwrap(connection.expectedIdentity),
            plan: "GOAT",
            windows: [
                try self.window(
                    id: "session",
                    name: "Session (5h)",
                    used: Metrics.sessionUsed,
                    now: now,
                    resetRule: "Rolling 5-hour"
                ),
                try self.window(
                    id: "weekly",
                    name: "Weekly",
                    used: Metrics.weeklyUsed,
                    now: now,
                    resetRule: "Weekly"
                ),
                try self.window(
                    id: "monthly",
                    name: "Monthly",
                    used: Metrics.monthlyUsed,
                    now: now,
                    resetRule: "Monthly"
                ),
            ],
            observedAt: now,
            isComplete: true
        )
    }

    static func restart(
        _ fixture: QuotaTestFixture,
        initial: [(connection: QuotaConnection, isVisible: Bool)]
    ) -> QuotaCoordinator {
        QuotaCoordinator(
            initial: initial,
            preferences: QuotaConsentPreferences(defaults: fixture.context.defaults),
            reader: QuotaReader(
                prepare: { request in
                    try await fixture.gate.prepare(request)
                },
                fetch: { connection in
                    try await fixture.gate.read(connection)
                },
                secrets: fixture.secrets.store,
                report: { _ in
                    throw QuotaFailure.unsupported
                }
            ),
            policy: .standard,
            now: { fixture.context.now },
            sleep: { try await fixture.clock.sleep($0) }
        )
    }

    static func settle(
        _ quota: QuotaCoordinator,
        deadline: ContinuousClock.Instant
    ) async throws {
        while quota.isRefreshing {
            guard ContinuousClock.now < deadline else {
                throw LocalHistoryTestSetupError.timeout
            }
            try await Task.sleep(for: .milliseconds(Metrics.waitMilliseconds))
        }
    }

    static func coordinator(_ context: LocalHistoryTestContext) -> QuotaCoordinator {
        QuotaCoordinator(
            initial: [],
            preferences: QuotaConsentPreferences(defaults: context.defaults),
            reader: QuotaReader(
                prepare: { _ in
                    throw QuotaFailure.offline
                },
                fetch: { _ in
                    throw QuotaFailure.offline
                },
                secrets: QuotaSecretTestStore().store,
                report: { _ in
                    throw QuotaFailure.unsupported
                }
            ),
            policy: .standard,
            now: { context.now },
            sleep: { try await Task.sleep(for: $0) }
        )
    }

    static func completeReadings(
        _ fixture: QuotaTestFixture,
        kimi: QuotaConnection,
        command: QuotaConnection
    ) async throws {
        try await fixture.gate.wait(for: Metrics.readCount, deadline: fixture.context.deadline)
        let kimiReading = try self.singleReading(
            kimi,
            plan: "Kimi Code",
            name: "Monthly",
            used: Metrics.kimiUsed,
            now: fixture.context.now
        )
        let commandReading = try self.goatReading(command, now: fixture.context.now)
        await fixture.gate.complete(kimi.id, result: .success(kimiReading))
        await fixture.gate.complete(command.id, result: .success(commandReading))
        try await fixture.settle()
    }
}

extension QuotaCoordinator {
    @discardableResult
    func moveBefore(_ targetToken: String, _ token: String) -> Bool {
        self.moveSubscription(token, .destination(.before(targetToken)))
    }
}
