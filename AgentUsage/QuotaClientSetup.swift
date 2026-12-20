import Foundation

enum QuotaKeySaveEvent {
    case created
    case failed(QuotaSecretFailure)
    case cleaned
    case cleanupFailed
}

struct QuotaKeySave: Equatable, Sendable {
    let connectionID: UUID
    let generation: UUID
    let entry: QuotaSavedKey

    var selectable: QuotaSavedKey {
        var result = self.entry
        result.cleanupOnly = false
        return result
    }

    func matches(_ state: QuotaConnectionState?) -> Bool {
        state?.id == self.connectionID && state?.generation == self.generation
            && state?.canEnable == true && state?.connection.apiBinding?.kind == self.entry.kind
            && state?.connection.apiBinding?.key.id == self.entry.id
    }

    @MainActor
    func run(
        key: QuotaAPIKey,
        store: QuotaSecretStore,
        preferences: QuotaConsentPreferences,
        completed: @MainActor (Self, QuotaKeySaveEvent) -> Bool
    ) async {
        do {
            try Task.checkCancellation()
            try await store.save(key, self.entry)
        } catch {
            do { try preferences.removeKey(self.entry) } catch {
                _ = completed(self, .cleanupFailed)
                return
            }
            let failure =
                error is CancellationError
                ? .cancelled : (error as? QuotaSecretFailure ?? .unavailable)
            _ = completed(self, .failed(failure))
            return
        }
        if !Task.isCancelled, completed(self, .created) {
            return
        }
        do {
            try await store.forget(self.entry)
            try preferences.removeKey(self.entry)
            _ = completed(self, .cleaned)
        } catch { _ = completed(self, .cleanupFailed) }
    }
}

struct QuotaSetupOperation: Equatable, Sendable {
    let token: UUID
    let kind: QuotaSetupKind
    let subscriptionID: String
    let targetID: UUID?
    let targetGeneration: UUID?
    let keyID: UUID?
    let savedKey: QuotaSavedKey?

    func isCurrent(_ connections: [UUID: QuotaConnectionState]) -> Bool {
        if let keyID {
            let duplicate = connections.values.contains { state in
                state.connection.apiBinding?.key.id == keyID
            }
            if duplicate {
                return false
            }
        }
        if let targetID {
            return connections[targetID]?.generation == self.targetGeneration
        }
        guard case .client = self.kind else {
            return true
        }
        return !connections.values.contains { $0.connection.binding?.kind == self.kind }
    }
}

struct QuotaSetupServices: Sendable {
    let preferences: QuotaConsentPreferences
    let reader: QuotaReader
}

struct QuotaSetupContext: Sendable {
    let startedAt: Date
    let now: Date
    let policy: QuotaRefreshPolicy
}

struct QuotaClientSetup: Sendable {
    private var operation: QuotaSetupOperation?
    private var status: String?
    private var statusSource: QuotaSetupSource?
    private var task: Task<Void, Never>?
    private var saved = QuotaSavedKeyState()

    var presentation: QuotaSetupPresentation {
        QuotaSetupPresentation(
            isConnecting: self.operation != nil,
            isSavingKey: self.saved.isSaving,
            savedKeys: self.saved.keys,
            savedKeysIssue: self.saved.issue,
            source: self.statusSource,
            status: self.status,
            keyMessages: self.saved.connectionMessages,
            savedKeyMessages: self.saved.itemMessages
        )
    }

    func isTargeting(_ id: UUID) -> Bool {
        self.operation?.targetID == id
    }

    func isTargeting(subscriptionID: String) -> Bool {
        self.operation?.subscriptionID == subscriptionID
    }

    func canUse(_ request: QuotaSetupRequest) -> Bool {
        guard case .saved(let entry) = request else {
            return true
        }
        return self.saved.issue == nil && !entry.cleanupOnly
            && self.saved.keys.contains(entry)
    }

    @MainActor
    mutating func start(
        _ request: QuotaSetupRequest,
        _ replacing: UUID?,
        _ connections: [UUID: QuotaConnectionState],
        _ services: QuotaSetupServices,
        completed:
            @escaping @MainActor (QuotaSetupOperation, Result<QuotaPrepared, any Error>) -> Void
    ) -> Task<Void, Never>? {
        self.loadKeys(services.preferences)
        guard self.canUse(request),
            request.permits(replacing: replacing, connections: connections)
        else {
            return nil
        }
        self.cancel()
        let target = replacing.flatMap { connections[$0] }
        let pending = QuotaSetupOperation(
            token: UUID(),
            kind: request.kind,
            subscriptionID: request.subscriptionID,
            targetID: target?.id,
            targetGeneration: target?.generation,
            keyID: request.keyID,
            savedKey: request.savedKey
        )
        self.statusSource = request.source
        self.operation = pending
        self.status = "Connecting…"
        let work = Task {
            let result: Result<QuotaPrepared, any Error>
            do {
                let prepared = try await services.reader.prepare(request)
                try Task.checkCancellation()
                result = .success(prepared)
            } catch { result = .failure(error) }
            completed(pending, result)
        }
        self.task = work
        return work
    }

    @MainActor
    mutating func resolve(
        _ pending: QuotaSetupOperation,
        result: Result<QuotaPrepared, any Error>,
        connections: [UUID: QuotaConnectionState],
        preferences: QuotaConsentPreferences,
        context: QuotaSetupContext
    ) -> QuotaConnectionState? {
        guard self.operation == pending else {
            return nil
        }
        guard pending.isCurrent(connections) else {
            self.cancel()
            return nil
        }
        if let entry = pending.savedKey {
            guard !entry.cleanupOnly, (try? preferences.savedKeys().contains(entry)) == true else {
                self.cancel()
                return nil
            }
        }
        do {
            let state = try QuotaConnectionState(
                prepared: result.get(),
                startedAt: context.startedAt,
                now: context.now,
                policy: context.policy
            )
            guard state.connection.binding?.kind == self.operation?.kind,
                state.connection.apiBinding?.key.id == self.operation?.keyID,
                state.savedKey == self.operation?.savedKey
            else {
                throw QuotaFailure.invalidResponse
            }
            self.finish(nil)
            return state
        } catch {
            let message =
                error is CancellationError
                ? "Connection cancelled"
                : ((error as? QuotaSecretFailure)?.message
                    ?? (error as? QuotaFailure ?? .invalidResponse).message)
            self.finish(message)
            return nil
        }
    }

    private mutating func finish(_ message: String?) {
        self.operation = nil
        self.task = nil
        self.status = message
    }

    mutating func cancel() {
        self.task?.cancel()
        self.finish("Connection cancelled")
    }

    mutating func cancel(subscriptionID: String) {
        guard self.isTargeting(subscriptionID: subscriptionID) else {
            return
        }
        self.cancel()
    }

    @MainActor
    mutating func loadKeys(_ preferences: QuotaConsentPreferences) {
        self.saved.loadKeys(preferences)
    }

    @MainActor
    mutating func save(
        _ state: QuotaConnectionState?,
        store: QuotaSecretStore,
        preferences: QuotaConsentPreferences,
        completed: @escaping @MainActor (QuotaKeySave, QuotaKeySaveEvent) -> Bool
    ) -> Task<Void, Never>? {
        self.saved.save(state, store: store, preferences: preferences, completed: completed)
    }

    @MainActor
    mutating func keyEvent(
        _ pending: QuotaKeySave,
        event: QuotaKeySaveEvent,
        state: QuotaConnectionState?,
        preferences: QuotaConsentPreferences
    ) -> Bool {
        self.saved.keyEvent(pending, event: event, state: state, preferences: preferences)
    }

    @MainActor
    mutating func forget(
        _ original: QuotaSavedKey,
        store: QuotaSecretStore,
        preferences: QuotaConsentPreferences,
        completed: @escaping @MainActor (QuotaSavedKey, Bool) -> Void
    ) -> Task<Void, Never>? {
        if self.operation?.savedKey?.hasSameItem(as: original) == true {
            self.cancel()
        }
        return self.saved.forget(
            original,
            store: store,
            preferences: preferences,
            completed: completed
        )
    }

    @MainActor
    mutating func forgot(
        _ entry: QuotaSavedKey,
        succeeded: Bool,
        preferences: QuotaConsentPreferences
    ) {
        self.saved.forgot(entry, succeeded: succeeded, preferences: preferences)
    }

    func cancelTasks() {
        self.task?.cancel()
        self.saved.cancelTasks()
    }
}
