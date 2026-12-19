import Foundation

private struct QuotaAttempt {
    let id: UUID
    let generation: UUID
    let startedAt: Date
    let read: Task<Void, Never>
    let timeout: Task<Void, Never>
    var isValid = true
    var queued = false
}

@MainActor
final class QuotaCoordinator: ObservableObject {
    @Published private(set) var connections: [UUID: QuotaConnectionState] = [:]
    @Published private(set) var presentationDate: Date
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

    init(
        preferences: QuotaConsentPreferences,
        reader: QuotaReader,
        policy: QuotaRefreshPolicy,
        now: @escaping @MainActor () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        precondition(
            policy.refreshInterval > .zero && policy.timeout > .zero && policy.retryDelay > .zero
        )
        precondition(policy.presentationInterval > .zero && policy.maximumWindows > 0)
        self.preferences = preferences
        self.reader = reader
        self.policy = policy
        self.now = now
        self.sleep = sleep
        self.presentationDate = now()
    }

    @discardableResult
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
    func connect(
        identity: QuotaIdentity,
        name: String,
        disclosure: String,
        fallback: String
    ) -> UUID {
        let connection = QuotaConnection(
            id: UUID(),
            name: name,
            disclosure: disclosure,
            fallback: fallback,
            expectedIdentity: identity,
            verifiedIdentity: identity
        )
        self.connections[connection.id] = QuotaConnectionState(
            connection: connection,
            isEnabled: false
        )
        return connection.id
    }

    @discardableResult
    func setEnabled(_ enabled: Bool, id: UUID) -> Bool {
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
                guard !Task.isCancelled else {
                    return
                }
                _ = self?.check(force: false)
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
        self.connections[id]?.generation = UUID()
        self.connections[id]?.clear()
        guard var attempt = self.attempts[id] else {
            return
        }
        attempt.isValid = false
        attempt.queued = false
        self.attempts[id] = attempt
        attempt.read.cancel()
        attempt.timeout.cancel()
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
            let crossesReset = state.windows.contains { window in
                window.needsCheck && window.pendingCutoff.map { active.startedAt < $0 } ?? false
            }
            active.queued = active.queued || !active.isValid || crossesReset
            self.attempts[id] = active
            return false
        }
        for index in state.windows.indices { state.windows[index].needsCheck = false }
        state.status = .checking
        self.connections[id] = state
        let token = UUID()
        let sourceReader = self.reader
        let connection = state.connection
        let read = Task<Void, Never> { [weak self] in
            let result = await sourceReader.read(connection)
            self?.completed(id, token: token, result: result)
        }
        let wait = self.sleep
        let duration = self.policy.timeout
        let timeout = Task<Void, Never> { [weak self] in
            do { try await wait(duration) } catch { return }
            self?.timedOut(id, token: token)
        }
        self.attempts[id] = QuotaAttempt(
            id: token,
            generation: state.generation,
            startedAt: instant,
            read: read,
            timeout: timeout
        )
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
                switch result {
                case .success(let reading):
                    try state.accept(
                        reading,
                        startedAt: attempt.startedAt,
                        now: self.now(),
                        policy: self.policy
                    )

                case .failure(let failure):
                    throw failure
                }
            } catch {
                let failure = error as? QuotaFailure ?? .invalidResponse
                if failure == .authenticationRequired {
                    self.invalidate(id)
                    self.preferences.remove(id)
                    state.clear()
                    state.isEnabled = false
                    state.requiresVerification = true
                    state.generation = UUID()
                }
                state.fail(failure, now: self.now(), policy: self.policy)
            }
            self.connections[id] = state
        }
        if attempt.queued || self.connections[id]?.needsResetCheck == true {
            _ = self.request(id, force: true)
        }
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

    deinit {
        self.visibleTask?.cancel()
        for attempt in self.attempts.values {
            attempt.read.cancel()
            attempt.timeout.cancel()
        }
    }
}
