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

struct QuotaSetupContext: Sendable {
    let startedAt: Date
    let now: Date
    let policy: QuotaRefreshPolicy
}

struct QuotaClientSetup: Sendable {
    private(set) var operation: QuotaSetupOperation?
    private var status: String?
    private var statusSource: QuotaSetupSource?
    private(set) var task: Task<Void, Never>?
    var savedKeys: [QuotaSavedKey] = []
    var savedKeysIssue: String?
    var saveOperation: QuotaKeySave?
    var saveTask: Task<Void, Never>?
    var forgetTasks: [QuotaSavedKey: Task<Void, Never>] = [:]
    var keyMessages: [UUID: String] = [:]
    var savedKeyMessages: [QuotaSavedKey: String] = [:]

    var presentation: QuotaSetupPresentation {
        QuotaSetupPresentation(
            isConnecting: self.operation != nil,
            isSavingKey: self.saveTask != nil,
            savedKeys: self.savedKeys,
            savedKeysIssue: self.savedKeysIssue,
            source: self.statusSource,
            status: self.status,
            keyMessages: self.keyMessages,
            savedKeyMessages: self.savedKeyMessages
        )
    }

    func canUse(_ request: QuotaSetupRequest) -> Bool {
        guard case .saved(let entry) = request else {
            return true
        }
        return self.savedKeysIssue == nil && !entry.cleanupOnly && self.savedKeys.contains(entry)
    }

    @MainActor
    mutating func start(
        request: QuotaSetupRequest,
        target: QuotaConnectionState?,
        reader: QuotaReader,
        completed:
            @escaping @MainActor (QuotaSetupOperation, Result<QuotaPrepared, any Error>) -> Void
    ) -> Task<Void, Never> {
        self.cancel()
        let pending = QuotaSetupOperation(
            token: UUID(),
            kind: request.kind,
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
                let prepared = try await reader.prepare(request)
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
}
