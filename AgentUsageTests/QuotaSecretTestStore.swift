import Foundation

actor QuotaSecretTestStore {
    enum Operation { case save, read, forget }

    private(set) var calls: [Operation] = []
    private var entries: [UUID: (entry: QuotaSavedKey, key: QuotaAPIKey)] = [:]
    private var saveGates: [CheckedContinuation<Void, Never>] = []
    private var readGates: [CheckedContinuation<Void, Never>] = []
    private var forgetGates: [CheckedContinuation<Void, Never>] = []
    private var gatesSave = false
    private var gatesRead = false
    private var gatesForget = false
    private var rejectsForget = false

    nonisolated var store: QuotaSecretStore {
        QuotaSecretStore(
            save: { try await self.save($0, entry: $1) },
            read: { try await self.read($0) },
            forget: { try await self.forget($0) }
        )
    }

    func configure(saveGate: Bool, readGate: Bool, rejectsForget: Bool) {
        self.gatesSave = saveGate
        self.gatesRead = readGate
        self.rejectsForget = rejectsForget
    }

    func seed(_ key: QuotaAPIKey, entry: QuotaSavedKey) {
        self.entries[entry.id] = (entry, key)
    }

    func contains(_ entry: QuotaSavedKey) -> Bool {
        guard let stored = self.entries[entry.id] else {
            return false
        }
        return stored.entry.hasSameItem(as: entry)
    }

    func gateForget(_ enabled: Bool) {
        self.gatesForget = enabled
    }

    func release() {
        let waiting = self.saveGates + self.readGates + self.forgetGates
        self.saveGates = []
        self.readGates = []
        self.forgetGates = []
        for continuation in waiting { continuation.resume() }
    }

    func wait(
        for operation: Operation,
        count: Int,
        deadline: ContinuousClock.Instant
    ) async throws {
        while self.calls.filter({ $0 == operation }).count < count {
            guard ContinuousClock.now < deadline else { throw LocalHistoryTestSetupError.timeout }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    private func save(_ key: QuotaAPIKey, entry: QuotaSavedKey) async throws {
        self.calls.append(.save)
        guard self.entries[entry.id] == nil else { throw QuotaSecretFailure.duplicate }
        self.entries[entry.id] = (entry, key)
        if self.gatesSave { await withCheckedContinuation { self.saveGates.append($0) } }
    }

    private func read(_ entry: QuotaSavedKey) async throws -> QuotaAPIKey {
        self.calls.append(.read)
        if self.gatesRead { await withCheckedContinuation { self.readGates.append($0) } }
        guard self.contains(entry), let key = self.entries[entry.id]?.key else {
            throw QuotaSecretFailure.notFound
        }
        return key
    }

    private func forget(_ entry: QuotaSavedKey) async throws {
        self.calls.append(.forget)
        if self.gatesForget { await withCheckedContinuation { self.forgetGates.append($0) } }
        guard !self.rejectsForget else { throw QuotaSecretFailure.unavailable }
        if self.contains(entry) { self.entries.removeValue(forKey: entry.id) }
    }
}
