import Foundation

extension QuotaClientSetup {
    @MainActor
    mutating func loadKeys(_ preferences: QuotaConsentPreferences) {
        do {
            self.savedKeys = try preferences.savedKeys()
            self.savedKeysIssue = nil
        } catch {
            self.savedKeys = []
            self.savedKeysIssue = QuotaSecretFailure.unavailable.message
        }
    }

    @MainActor
    mutating func save(
        _ state: QuotaConnectionState?,
        store: QuotaSecretStore,
        preferences: QuotaConsentPreferences,
        completed: @escaping @MainActor (QuotaKeySave, QuotaKeySaveEvent) -> Bool
    ) -> Task<Void, Never>? {
        guard self.saveTask == nil, let state, state.canEnable,
            let binding = state.connection.apiBinding
        else {
            return nil
        }
        let entry = QuotaSavedKey(
            id: binding.key.id,
            kind: binding.kind,
            creation: UUID(),
            cleanupOnly: true
        )
        do {
            guard try !preferences.savedKeys().contains(where: { $0.id == entry.id }) else {
                throw QuotaSecretFailure.duplicate
            }
            try preferences.saveKey(entry)
        } catch {
            self.keyMessages[state.id] = (error as? QuotaSecretFailure ?? .unavailable).message
            return nil
        }
        self.loadKeys(preferences)
        let pending = QuotaKeySave(
            connectionID: state.id,
            generation: state.generation,
            entry: entry
        )
        self.saveOperation = pending
        self.keyMessages[state.id] = "Saving key…"
        let work = Task {
            await pending.run(
                key: binding.key,
                store: store,
                preferences: preferences,
                completed: completed
            )
        }
        self.saveTask = work
        return work
    }

    @MainActor
    mutating func keyEvent(
        _ pending: QuotaKeySave,
        event: QuotaKeySaveEvent,
        state: QuotaConnectionState?,
        preferences: QuotaConsentPreferences
    ) -> Bool {
        if case .created = event {
            guard self.saveOperation == pending, pending.matches(state),
                (try? preferences.savedKeys().contains(pending.entry)) == true
            else {
                return false
            }
            do { try preferences.saveKey(pending.selectable) } catch {
                return false
            }
            self.keyMessages.removeValue(forKey: pending.connectionID)
        } else {
            switch event {
            case .failed(let failure):
                self.keyMessages[pending.connectionID] = failure.message

            case .cleanupFailed:
                self.keyMessages[pending.connectionID] =
                    "Saved-key cleanup incomplete. Retry Forget."
                self.savedKeyMessages[pending.entry] = "Saved-key cleanup incomplete. Retry Forget."

            default:
                self.keyMessages[pending.connectionID] = "Save cancelled"
            }
        }
        self.loadKeys(preferences)
        if self.saveOperation == pending {
            self.saveOperation = nil
            self.saveTask = nil
        }
        return true
    }

    @MainActor
    mutating func forget(
        _ original: QuotaSavedKey,
        store: QuotaSecretStore,
        preferences: QuotaConsentPreferences,
        completed: @escaping @MainActor (QuotaSavedKey, Bool) -> Void
    ) -> Task<Void, Never>? {
        let entry = original.cleanupIntent
        do {
            guard try preferences.savedKeys().contains(original) else {
                return nil
            }
            try preferences.saveKey(entry)
        } catch {
            self.savedKeyMessages[entry] = "Saved-key cleanup incomplete. Retry Forget."
            return nil
        }
        self.loadKeys(preferences)
        if self.operation?.savedKey?.hasSameItem(as: entry) == true {
            self.cancel()
        }
        if self.saveOperation?.entry.hasSameItem(as: entry) == true {
            self.saveTask?.cancel()
            return self.saveTask
        }
        if let existing = self.forgetTasks[entry] {
            return existing
        }
        let work = Task {
            do {
                try await store.forget(entry)
                try preferences.removeKey(entry)
                completed(entry, true)
            } catch { completed(entry, false) }
        }
        self.forgetTasks[entry] = work
        return work
    }

    @MainActor
    mutating func forgot(
        _ entry: QuotaSavedKey,
        succeeded: Bool,
        preferences: QuotaConsentPreferences
    ) {
        guard self.forgetTasks[entry] != nil else {
            return
        }
        self.forgetTasks.removeValue(forKey: entry)
        self.savedKeyMessages[entry] =
            succeeded ? nil : "Saved-key cleanup incomplete. Retry Forget."
        self.loadKeys(preferences)
    }

    func cancelTasks() {
        self.task?.cancel()
        self.saveTask?.cancel()
        for pendingTask in self.forgetTasks.values {
            pendingTask.cancel()
        }
    }
}
