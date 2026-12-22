import Foundation
import XCTest

actor QuotaFetchGate {
    private(set) var calls: [QuotaConnection] = []
    private var pending: [UUID: CheckedContinuation<QuotaReading, any Error>] = [:]
    private var isClosed = false
    private(set) var setups: [QuotaSetupRequest] = []
    private var pendingSetups: [Int: CheckedContinuation<QuotaPrepared, any Error>] = [:]

    func read(_ connection: QuotaConnection) async throws -> QuotaReading {
        guard !self.isClosed else { throw CancellationError() }
        self.calls.append(connection)
        guard self.pending[connection.id] == nil else { throw QuotaFailure.invalidResponse }
        return try await withCheckedThrowingContinuation { self.pending[connection.id] = $0 }
    }

    func prepare(_ request: QuotaSetupRequest) async throws -> QuotaPrepared {
        guard !self.isClosed else { throw CancellationError() }
        let index = self.setups.count
        self.setups.append(request)
        return try await withCheckedThrowingContinuation { self.pendingSetups[index] = $0 }
    }

    func completeSetup(_ index: Int, result: Result<QuotaPrepared, QuotaFailure>) {
        guard let continuation = self.pendingSetups.removeValue(forKey: index) else {
            return
        }
        switch result {
        case .success(let prepared):
            continuation.resume(returning: prepared)

        case .failure(let failure):
            continuation.resume(throwing: failure)
        }
    }

    func waitForSetup(_ count: Int, deadline: ContinuousClock.Instant) async throws {
        while self.setups.count < count {
            guard ContinuousClock.now < deadline else { throw LocalHistoryTestSetupError.timeout }
            try await Task.sleep(for: .milliseconds(1))
        }
        guard self.setups.count == count else {
            throw LocalHistoryTestSetupError.unexpectedReadCount
        }
    }

    func complete(_ id: UUID, result: Result<QuotaReading, QuotaFailure>) {
        guard let continuation = self.pending.removeValue(forKey: id) else {
            return
        }
        switch result {
        case .success(let reading):
            continuation.resume(returning: reading)

        case .failure(let failure):
            continuation.resume(throwing: failure)
        }
    }

    func wait(for count: Int, deadline: ContinuousClock.Instant) async throws {
        while self.calls.count < count {
            guard ContinuousClock.now < deadline else { throw LocalHistoryTestSetupError.timeout }
            try await Task.sleep(for: .milliseconds(1))
        }
        guard self.calls.count == count else {
            throw LocalHistoryTestSetupError.unexpectedReadCount
        }
    }

    func finish() {
        self.isClosed = true
        let waiting = Array(self.pending.values)
        self.pending.removeAll()
        for continuation in waiting { continuation.resume(throwing: CancellationError()) }
        let setupsWaiting = Array(self.pendingSetups.values)
        self.pendingSetups.removeAll()
        for continuation in setupsWaiting { continuation.resume(throwing: CancellationError()) }
    }
}

actor QuotaElapsedClock {
    private struct Waiter {
        let duration: Duration
        let deadline: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }

    private var elapsed = Duration.zero
    private var waiters: [UUID: Waiter] = [:]
    private var isClosed = false

    func sleep(_ duration: Duration) async throws {
        try Task.checkCancellation()
        let id = UUID()
        try await withTaskCancellationHandler {
            let _: Void = try await withCheckedThrowingContinuation { continuation in
                if self.isClosed || Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    self.waiters[id] = Waiter(
                        duration: duration,
                        deadline: self.elapsed + duration,
                        continuation: continuation
                    )
                }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    func advance(_ duration: Duration) {
        self.elapsed += duration
        let due = self.waiters.filter { $0.value.deadline <= self.elapsed }
        for (id, waiter) in due {
            self.waiters.removeValue(forKey: id)
            waiter.continuation.resume()
        }
    }

    func wait(for duration: Duration, deadline: ContinuousClock.Instant) async throws {
        while !self.waiters.values.contains(where: { $0.duration == duration }) {
            guard ContinuousClock.now < deadline else { throw LocalHistoryTestSetupError.timeout }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    func finish() {
        self.isClosed = true
        let waiting = Array(self.waiters.values)
        self.waiters.removeAll()
        for waiter in waiting { waiter.continuation.resume(throwing: CancellationError()) }
    }

    private func cancel(_ id: UUID) {
        self.waiters.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError())
    }
}

@MainActor
final class QuotaTestFixture {
    let context: LocalHistoryTestContext
    let gate = QuotaFetchGate()
    let clock = QuotaElapsedClock()
    let secrets = QuotaSecretTestStore()
    let quota: QuotaCoordinator

    convenience init() throws {
        try self.init(initial: [])
    }

    init(initial: [(connection: QuotaConnection, isVisible: Bool)]) throws {
        let localContext = try LocalHistoryTestContext()
        self.context = localContext
        let replyGate = self.gate
        let elapsedClock = self.clock
        let preferences = QuotaConsentPreferences(defaults: localContext.defaults)
        for entry in initial { try preferences.save(true, for: entry.connection) }
        self.quota = QuotaCoordinator(
            initial: initial,
            preferences: preferences,
            reader: QuotaReader(
                prepare: { request in
                    try await replyGate.prepare(request)
                },
                fetch: { connection in
                    try await replyGate.read(connection)
                },
                secrets: self.secrets.store,
                report: { _ in
                    throw QuotaFailure.unsupported
                }
            ),
            policy: .standard,
            now: { localContext.now },
            sleep: { try await elapsedClock.sleep($0) }
        )
    }

    static func connection(_ account: String) throws -> QuotaConnection {
        let identity = try QuotaIdentity(
            providerID: "synthetic",
            accountID: account,
            workspaceID: nil
        )
        return QuotaConnection(
            id: UUID(),
            name: "Synthetic",
            disclosure: "Synthetic only",
            fallback: "Provider usage",
            expectedIdentity: identity,
            verifiedIdentity: identity,
            binding: nil
        )
    }

    func connect(_ account: String) throws -> UUID {
        let connection = try Self.connection(account)
        guard self.quota.restore(connection) else { throw LocalHistoryTestSetupError.missingStore }
        return connection.id
    }

    func restoreEnabled(_ account: String) throws -> UUID {
        let connection = try Self.connection(account)
        try QuotaConsentPreferences(defaults: self.context.defaults).save(true, for: connection)
        guard self.quota.restore(connection) else { throw LocalHistoryTestSetupError.missingStore }
        return connection.id
    }

    func reading(_ id: UUID, used: Double, plan: String?) throws -> QuotaReading {
        let connection = try XCTUnwrap(self.quota.connections[id]?.connection)
        let identity = try XCTUnwrap(connection.expectedIdentity)
        let window = try QuotaReadingWindow(
            id: "week",
            name: "Weekly",
            usedPercent: used,
            isBlocked: false,
            resetAt: nil,
            resetRule: "Reset time unavailable"
        )
        return QuotaReading(
            identity: identity,
            plan: plan,
            windows: [window],
            observedAt: self.context.now,
            isComplete: true
        )
    }

    func advance(_ duration: Duration) async {
        self.context.now += duration / .seconds(1)
        await self.clock.advance(duration)
    }

    func settle() async throws {
        while self.quota.isRefreshing {
            guard ContinuousClock.now < self.context.deadline else {
                throw LocalHistoryTestSetupError.timeout
            }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    func close() {
        self.quota.panelClosed()
        for id in self.quota.connections.keys { self.quota.disconnect(id) }
        self.context.clean()
        Task {
            await self.gate.finish()
            await self.secrets.release()
            await self.clock.finish()
        }
    }
}
