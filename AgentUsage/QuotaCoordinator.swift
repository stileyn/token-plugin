import Foundation

@MainActor
final class QuotaCoordinator: ObservableObject {
    @Published private(set) var connections: [UUID: QuotaConnectionState] = [:]
    @Published private(set) var presentationDate: Date
    @Published private var client = QuotaClientSetup()
    let subscriptionState: QuotaSubscriptionLayoutState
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
    var setup: QuotaSetupPresentation { self.client.presentation }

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
        self.subscriptionState = QuotaSubscriptionLayoutState(preferences: preferences)
        self.client.loadKeys(preferences)
        for entry in QuotaSubscriptionID.orderedInitial(initial) {
            _ =
                entry.isVisible
                ? self.restore(entry.connection)
                : self.restore(entry.connection, false)
        }
    }

    func connect(_ request: QuotaSetupRequest, replacing target: UUID?) -> Task<Void, Never>? {
        if self.isHiddenSetup(request, replacing: target) {
            return nil
        }
        let startedAt = self.now()
        let ops = QuotaSetupServices(preferences: self.preferences, reader: self.reader)
        return self.client.start(request, target, self.connections, ops) { [weak self] ope, res in
            self?.connected(ope, result: res, startedAt: startedAt)
        }
    }

    func cancelConnection() { self.client.cancel() }

    func cancelSubscriptionSetup(_ token: String) { self.client.cancel(subscriptionID: token) }

    func restore(_ connection: QuotaConnection) -> Bool { self.restore(connection, true) }

    private func restore(_ connection: QuotaConnection, _ defaultVisible: Bool) -> Bool {
        let result = self.subscriptionState.restoreManagedConnection(
            connection, &self.connections, self.retired, self.preferences, defaultVisible
        )
        if result == .invalidated {
            self.invalidate(connection.id)
            self.preferences.remove(connection.id)
        }
        return result == .inserted
    }

    @discardableResult
    func setEnabled(_ enabled: Bool, id: UUID) -> Bool {
        if !enabled, self.client.isTargeting(id) { self.client.cancel() }
        guard let state = self.connections[id], !enabled || state.canEnable,
            (try? self.preferences.save(enabled, for: state.connection)) != nil
        else { return false }
        if self.connections[id]?.isEnabled == enabled {
            return true
        }
        self.invalidate(id)
        self.connections[id]?.isEnabled = enabled
        if enabled { _ = self.request(id, force: true) }
        if enabled, self.isPresented, self.visibleTask == nil { self.panelOpened() }
        return true
    }

    func setReportsEnabled(_ enabled: Bool, id: UUID) -> Bool {
        guard let state = self.connections[id], !enabled || state.canEnable,
            (try? self.preferences.saveReports(enabled, for: state.connection)) != nil
        else { return false }
        self.connections[id]?.isReportsEnabled = enabled
        return true
    }

    func setVisible(_ visible: Bool, id: UUID) {
        guard let state = self.connections[id], state.isVisible != visible else {
            return
        }
        if !visible { self.client.cancel(subscriptionID: state.subscriptionID) }
        self.subscriptionState.setVisible(visible, token: state.subscriptionID)
        self.invalidate(id)
        self.connections[id]?.isVisible = visible
        if visible { _ = self.request(id, force: true) }
    }

    func disconnect(_ id: UUID) { self.disconnect(id, removingSubscription: true) }

    private func disconnect(_ id: UUID, removingSubscription: Bool) {
        let token = self.connections[id]?.subscriptionID
        if let entry = self.connections[id]?.savedKey { _ = self.forgetKey(entry) }
        if removingSubscription, let token { self.subscriptionState.remove(token) }
        self.invalidate(id)
        self.preferences.remove(id)
        self.connections.removeValue(forKey: id)
        self.retired.insert(id)
    }

    @discardableResult
    func refresh() -> Bool { self.check(force: true) }

    @discardableResult
    func refresh(_ id: UUID) -> Bool { self.request(id, force: true) }

    func didWake() { _ = self.check(force: true) }

    func panelOpened() {
        self.panelClosed()
        self.isPresented = true
        _ = self.check(force: false)
        if !self.connections.isEmpty {
            self.visibleTask = self.policy.presentationTask(sleep: self.sleep) { [weak self] in
                _ = self?.check(force: false)
            }
        }
    }

    func panelClosed() {
        self.isPresented = false
        self.visibleTask?.cancel()
        self.visibleTask = nil
    }

    func shutdown() {
        self.panelClosed()
        self.client.cancel()
        self.client.cancelTasks()
        for id in self.attempts.keys { self.attempts[id]?.retire(clearQueue: true) }
    }

    private func check(force: Bool) -> Bool {
        self.presentationDate = self.now()
        return self.connections.keys.map { self.request($0, force: force) }.contains(true)
    }

    private func invalidate(_ id: UUID) {
        if self.client.isTargeting(id) { self.client.cancel() }
        self.connections[id]?.generation = UUID()
        self.connections[id]?.clear()
        self.attempts[id]?.retire(clearQueue: true)
    }

    private func request(_ id: UUID, force: Bool) -> Bool {
        let instant = self.now()
        self.connections[id]?.expire(at: instant)
        guard var state = self.connections[id],
            state.shouldCheck(at: instant, force: force, policy: self.policy)
        else { return false }
        if let active = self.attempts[id] {
            self.attempts[id] = active.queueing(for: state)
            return false
        }
        self.connections[id] = state.beginCheck()
        self.attempts[id] = QuotaAttempt(
            source: (state, instant), reader: self.reader, policy: self.policy, sleep: self.sleep
        ) { [weak self] token, event in
            self?.attemptEvent(id, token: token, event: event)
        }
        return true
    }

    private func connected(
        _ operation: QuotaSetupOperation,
        result: Result<QuotaPrepared, any Error>,
        startedAt: Date
    ) {
        if self.subscriptionState.presentation.isHidden(operation.subscriptionID) {
            self.client.cancel(subscriptionID: operation.subscriptionID)
            return
        }
        let context = QuotaSetupContext(startedAt: startedAt, now: self.now(), policy: self.policy)
        guard
            var state = self.client.resolve(
                operation,
                result: result,
                connections: self.connections,
                preferences: self.preferences,
                context: context
            )
        else { return }
        if let target = operation.targetID {
            let remove = self.connections[target]?.subscriptionID != state.subscriptionID
            self.disconnect(target, removingSubscription: remove)
        }
        state = prepareConnectedQuotaState(state, layoutState: self.subscriptionState)
        self.connections[state.id] = state
        if self.isPresented, self.visibleTask == nil { self.panelOpened() }
        if state.isVisible, state.needsResetCheck { _ = self.request(state.id, force: true) }
    }

    private func attemptEvent(_ id: UUID, token: UUID, event: QuotaAttemptEvent) {
        guard var attempt = self.attempts[id], attempt.id == token else {
            return
        }
        let instant = self.now()
        switch event {
        case .completed(let result):
            self.attempts.removeValue(forKey: id)
            let done = attempt.finish(result: result, current: self.connections[id], now: instant)
            if done.revoke {
                if self.client.isTargeting(id) { self.client.cancel() }
                self.preferences.remove(id)
            }
            if let state = done.state { self.connections[id] = state }
            if done.followUp || self.connections[id]?.needsResetCheck == true {
                _ = self.request(id, force: true)
            }

        case .timedOut:
            let state = attempt.timingOut(self.connections[id], token: token, now: instant)
            if let state {
                self.attempts[id] = attempt
                self.connections[id] = state
            }
        }
    }

    func saveKey(_ id: UUID) -> Task<Void, Never>? {
        self.client.save(
            self.connections[id],
            store: self.reader.secrets,
            preferences: self.preferences
        ) { [weak self] pending, event in
            guard let self else {
                return false
            }
            let accepted = self.client.keyEvent(
                pending,
                event: event,
                state: self.connections[pending.connectionID],
                preferences: self.preferences
            )
            if accepted, case .created = event {
                self.connections[pending.connectionID]?.savedKey = pending.selectable
            }
            return accepted
        }
    }

    func forgetKey(_ entry: QuotaSavedKey) -> Task<Void, Never>? {
        let storedPreferences = self.preferences
        let work = self.client.forget(
            entry,
            store: self.reader.secrets,
            preferences: storedPreferences
        ) { [weak self] forgotten, succeeded in
            self?.client.forgot(forgotten, succeeded: succeeded, preferences: storedPreferences)
        }
        if work != nil { unpinSavedKey(entry, from: &self.connections) }
        return work
    }

    isolated deinit {
        self.client.cancelTasks()
        self.visibleTask?.cancel()
        for attempt in self.attempts.values { attempt.cancel() }
    }
}
