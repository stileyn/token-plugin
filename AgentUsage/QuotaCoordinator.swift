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

    func updating(
        _ state: QuotaConnectionState?,
        result: Result<QuotaReading, QuotaFailure>,
        now: Date,
        policy: QuotaRefreshPolicy
    ) -> QuotaConnectionState? {
        guard let state, self.isValid, state.generation == self.generation, state.isEligible else {
            return nil
        }
        var next = state
        do {
            try next.accept(result.get(), startedAt: self.startedAt, now: now, policy: policy)
        } catch {
            next.fail(error as? QuotaFailure ?? .invalidResponse, now: now, policy: policy)
        }
        return next
    }

    mutating func retire(clearQueue: Bool) {
        self.isValid = false
        if clearQueue { self.queued = false }
        self.cancel()
    }

    mutating func timingOut(
        _ state: QuotaConnectionState?,
        token: UUID,
        now: Date,
        policy: QuotaRefreshPolicy
    ) -> QuotaConnectionState? {
        guard var state, self.id == token, self.isValid, state.generation == self.generation else {
            return nil
        }
        self.retire(clearQueue: false)
        state.fail(.timedOut, now: now, policy: policy)
        return state
    }
}

@MainActor
final class QuotaCoordinator: ObservableObject {
    @Published var connections: [UUID: QuotaConnectionState] = [:]
    @Published private(set) var presentationDate: Date
    @Published var clientSetup = QuotaClientSetup()
    let preferences: QuotaConsentPreferences
    let reader: QuotaReader
    private let policy: QuotaRefreshPolicy
    private let now: @MainActor () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private var attempts: [UUID: QuotaAttempt] = [:]
    private var retired: Set<UUID> = []
    private var visibleTask: Task<Void, Never>?
    private var isPresented = false

    var isRefreshing: Bool { self.attempts.values.contains(where: \.isValid) }
    var currentDate: Date { self.now() }
    var setup: QuotaSetupPresentation { self.clientSetup.presentation }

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
        self.clientSetup.loadKeys(preferences)
        for entry in initial where self.restore(entry.connection) {
            self.setVisible(entry.isVisible, id: entry.connection.id)
        }
    }

    func connect(_ request: QuotaSetupRequest, replacing: UUID?) -> Task<Void, Never>? {
        self.clientSetup.loadKeys(self.preferences)
        guard self.clientSetup.canUse(request),
            request.permits(replacing: replacing, connections: self.connections)
        else {
            return nil
        }
        let startedAt = self.now()
        return self.clientSetup.start(
            request: request,
            target: replacing.flatMap { self.connections[$0] },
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
        if let entry = self.connections[id]?.savedKey { _ = self.forgetKey(entry) }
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
        self.visibleTask = self.policy.presentationTask(sleep: self.sleep) { [weak self] in
            _ = self?.check(force: false)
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
        attempt.retire(clearQueue: true)
        self.attempts[id] = attempt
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
        if let next = attempt.updating(
            self.connections[id],
            result: result,
            now: self.now(),
            policy: self.policy
        ) {
            if !next.canEnable {
                if self.clientSetup.operation?.targetID == id { self.clientSetup.cancel() }
                self.preferences.remove(id)
            }
            self.connections[id] = next
        }
        if attempt.queued || self.connections[id]?.needsResetCheck == true {
            _ = self.request(id, force: true)
        }
    }

    private func connected(
        _ operation: QuotaSetupOperation,
        result: Result<QuotaPrepared, any Error>,
        startedAt: Date
    ) {
        guard
            let state = self.clientSetup.resolve(
                operation,
                result: result,
                connections: self.connections,
                preferences: self.preferences,
                context: QuotaSetupContext(
                    startedAt: startedAt,
                    now: self.now(),
                    policy: self.policy
                )
            )
        else { return }
        if let target = operation.targetID { self.disconnect(target) }
        self.connections[state.id] = state
        if self.isPresented, self.visibleTask == nil { self.panelOpened() }
        if state.needsResetCheck { _ = self.request(state.id, force: true) }
    }

    private func timedOut(_ id: UUID, token: UUID) {
        guard var attempt = self.attempts[id],
            let state = attempt.timingOut(
                self.connections[id],
                token: token,
                now: self.now(),
                policy: self.policy
            )
        else { return }
        self.attempts[id] = attempt
        self.connections[id] = state
    }

    isolated deinit {
        self.clientSetup.cancelTasks()
        self.visibleTask?.cancel()
        for attempt in self.attempts.values { attempt.cancel() }
    }
}
