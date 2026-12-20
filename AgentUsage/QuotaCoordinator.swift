import Foundation

private enum QuotaAttemptEvent {
    case completed(Result<QuotaReading, QuotaFailure>)
    case timedOut
}

private struct QuotaAttempt {
    let id: UUID
    let generation: UUID
    let startedAt: Date
    let read: Task<Void, Never>
    let timeout: Task<Void, Never>
    var isValid = true
    var queued = false

    @MainActor
    init(
        source: (state: QuotaConnectionState, startedAt: Date),
        reader: QuotaReader,
        policy: QuotaRefreshPolicy,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
        notify: @escaping @MainActor (UUID, QuotaAttemptEvent) -> Void
    ) {
        let token = UUID()
        let connection = source.state.connection
        self.id = token
        self.generation = source.state.generation
        self.startedAt = source.startedAt
        self.read = Task { notify(token, .completed(await reader.read(connection))) }
        self.timeout = Task {
            do { try await sleep(policy.timeout) } catch { return }
            notify(token, .timedOut)
        }
    }
    func cancel() {
        self.read.cancel()
        self.timeout.cancel()
    }
}

@MainActor
final class QuotaCoordinator: ObservableObject {
    @Published private(set) var connections: [UUID: QuotaConnectionState] = [:]
    @Published private(set) var presentationDate: Date
    @Published private var clientSetup = QuotaClientSetup()
    private let preferences: QuotaConsentPreferences
    private let reader: QuotaReader
    private let policy: QuotaRefreshPolicy
    private let now: @MainActor () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private var attempts: [UUID: QuotaAttempt] = [:]
    private var retired: Set<UUID> = []
    private var visibleTask: Task<Void, Never>?
    private var isPresented = false

    var isRefreshing: Bool { self.attempts.values.contains(where: \.isValid) }
    var currentDate: Date { self.now() }
    var isConnecting: Bool { self.clientSetup.operation != nil }

    init(
        initial: [(connection: QuotaConnection, isVisible: Bool)],
        preferences: QuotaConsentPreferences,
        reader: QuotaReader,
        policy: QuotaRefreshPolicy,
        now: @escaping @MainActor () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        precondition(policy.isValid)
        self.preferences = preferences
        self.reader = reader
        self.policy = policy
        self.now = now
        self.sleep = sleep
        self.presentationDate = now()
        for entry in initial where self.restore(entry.connection) {
            self.setVisible(entry.isVisible, id: entry.connection.id)
        }
    }

    func connectionStatus(kind: QuotaClientKind, executable: URL?) -> String? {
        self.clientSetup.message(kind: kind, executable: executable)
    }

    func connect(_ url: URL, kind: QuotaClientKind, replacing: UUID?) -> Task<Void, Never>? {
        let target = self.connections.values.first { $0.connection.clientBinding?.kind == kind }
        guard replacing == target?.id else {
            return nil
        }
        let startedAt = self.now()
        return self.clientSetup.start(
            url: url,
            kind: kind,
            target: target,
            reader: self.reader
        ) { [weak self] operation, result in
            self?.connected(operation, result: result, startedAt: startedAt)
        }
    }

    func cancelConnection() { self.clientSetup.cancel() }

    func restore(_ connection: QuotaConnection) -> Bool {
        guard !self.retired.contains(connection.id) else {
            return false
        }
        if let existing = self.connections[connection.id] {
            let changed =
                existing.connection.expectedIdentity != connection.expectedIdentity
                || existing.connection.verifiedIdentity != connection.verifiedIdentity
            if changed {
                self.invalidate(connection.id)
                self.preferences.remove(connection.id)
                self.connections[connection.id]?.isEnabled = false
                self.connections[connection.id]?.requiresVerification = true
            }
            return false
        }
        self.connections[connection.id] = QuotaConnectionState(
            connection: connection,
            isEnabled: self.preferences.enabled(for: connection)
        )
        return true
    }

    @discardableResult
    func setEnabled(_ enabled: Bool, id: UUID) -> Bool {
        if !enabled, self.clientSetup.operation?.targetID == id { self.clientSetup.cancel() }
        guard let state = self.connections[id], !enabled || state.canEnable
        else {
            return false
        }
        do { try self.preferences.save(enabled, for: state.connection) } catch { return false }
        guard self.connections[id]?.isEnabled != enabled else {
            return true
        }
        self.invalidate(id)
        self.connections[id]?.isEnabled = enabled
        if enabled { _ = self.request(id, force: true) }
        if enabled, self.isPresented, self.visibleTask == nil { self.panelOpened() }
        return true
    }

    func setVisible(_ visible: Bool, id: UUID) {
        if !visible, self.clientSetup.operation?.targetID == id { self.clientSetup.cancel() }
        guard self.connections[id]?.isVisible != visible else {
            return
        }
        self.invalidate(id)
        self.connections[id]?.isVisible = visible
        if visible { _ = self.request(id, force: true) }
    }

    func disconnect(_ id: UUID) {
        self.invalidate(id)
        self.preferences.remove(id)
        self.connections.removeValue(forKey: id)
        self.retired.insert(id)
    }

    @discardableResult
    func refresh() -> Bool {
        self.check(force: true)
    }

    @discardableResult
    func refresh(_ id: UUID) -> Bool {
        self.request(id, force: true)
    }

    func didWake() { _ = self.check(force: true) }

    func panelOpened() {
        self.panelClosed()
        self.isPresented = true
        _ = self.check(force: false)
        guard !self.connections.isEmpty else {
            return
        }
        let wait = self.sleep
        let interval = self.policy.presentationInterval
        self.visibleTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await wait(interval) } catch { return }
                if !Task.isCancelled { _ = self?.check(force: false) }
            }
        }
    }

    func panelClosed() {
        self.isPresented = false
        self.visibleTask?.cancel()
        self.visibleTask = nil
    }

    private func check(force: Bool) -> Bool {
        self.presentationDate = self.now()
        var started = false
        for id in self.connections.keys where self.request(id, force: force) {
            started = true
        }
        return started
    }

    private func invalidate(_ id: UUID) {
        if self.clientSetup.operation?.targetID == id { self.clientSetup.cancel() }
        self.connections[id]?.generation = UUID()
        self.connections[id]?.clear()
        guard var attempt = self.attempts[id] else {
            return
        }
        attempt.isValid = false
        attempt.queued = false
        self.attempts[id] = attempt
        attempt.cancel()
    }

    private func request(_ id: UUID, force: Bool) -> Bool {
        let instant = self.now()
        self.connections[id]?.expire(at: instant)
        guard var state = self.connections[id],
            state.shouldCheck(at: instant, force: force, policy: self.policy)
        else {
            return false
        }
        if var active = self.attempts[id] {
            let crossesReset = state.crossesReset(since: active.startedAt)
            active.queued = active.queued || !active.isValid || crossesReset
            self.attempts[id] = active
            return false
        }
        state.beginCheck()
        self.connections[id] = state
        self.attempts[id] = QuotaAttempt(
            source: (state, instant),
            reader: self.reader,
            policy: self.policy,
            sleep: self.sleep
        ) { [weak self] token, event in
            switch event {
            case .completed(let result):
                self?.completed(id, token: token, result: result)

            case .timedOut:
                self?.timedOut(id, token: token)
            }
        }
        return true
    }

    private func completed(_ id: UUID, token: UUID, result: Result<QuotaReading, QuotaFailure>) {
        guard let attempt = self.attempts[id], attempt.id == token else {
            return
        }
        self.attempts.removeValue(forKey: id)
        attempt.timeout.cancel()
        let current = attempt.isValid && self.connections[id]?.generation == attempt.generation
        if current, var state = self.connections[id], state.isEligible {
            do {
                try state.accept(
                    result.get(),
                    startedAt: attempt.startedAt,
                    now: self.now(),
                    policy: self.policy
                )
            } catch {
                let failure = error as? QuotaFailure ?? .invalidResponse
                if failure == .authenticationRequired {
                    if self.clientSetup.operation?.targetID == id { self.clientSetup.cancel() }
                    self.preferences.remove(id)
                }
                state.fail(failure, now: self.now(), policy: self.policy)
            }
            self.connections[id] = state
        }
        if attempt.queued || self.connections[id]?.needsResetCheck == true {
            _ = self.request(id, force: true)
        }
    }

    private func connected(
        _ operation: QuotaClientSetup.Operation,
        result: Result<QuotaCLIPrepared, any Error>,
        startedAt: Date
    ) {
        guard self.clientSetup.accepts(operation, connections: self.connections),
            let state = self.clientSetup.resolve(
                result,
                startedAt: startedAt,
                now: self.now(),
                policy: self.policy
            )
        else { return }
        if let target = operation.targetID { self.disconnect(target) }
        self.connections[state.id] = state
        if self.isPresented, self.visibleTask == nil { self.panelOpened() }
        if state.needsResetCheck { _ = self.request(state.id, force: true) }
    }

    private func timedOut(_ id: UUID, token: UUID) {
        guard var attempt = self.attempts[id], attempt.id == token, attempt.isValid,
            var state = self.connections[id], state.generation == attempt.generation
        else { return }
        attempt.isValid = false
        self.attempts[id] = attempt
        attempt.read.cancel()
        state.fail(.timedOut, now: self.now(), policy: self.policy)
        self.connections[id] = state
    }

    isolated deinit {
        self.clientSetup.task?.cancel()
        self.visibleTask?.cancel()
        for attempt in self.attempts.values { attempt.cancel() }
    }
}
