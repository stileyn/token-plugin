import Foundation

struct QuotaClientSetup: Sendable {
    struct Operation: Equatable, Sendable {
        let token: UUID
        let kind: QuotaClientKind
        let targetID: UUID?
        let targetGeneration: UUID?

        func isCurrent(_ connections: [UUID: QuotaConnectionState]) -> Bool {
            if let targetID {
                return connections[targetID]?.generation == self.targetGeneration
            }
            return !connections.values.contains { $0.connection.clientBinding?.kind == self.kind }
        }
    }

    private(set) var operation: Operation?
    private var status: String?
    private var statusKind: QuotaClientKind?
    private var statusURL: URL?
    private(set) var task: Task<Void, Never>?

    @MainActor
    mutating func start(
        url: URL,
        kind: QuotaClientKind,
        target: QuotaConnectionState?,
        reader: QuotaReader,
        completed: @escaping @MainActor (Operation, Result<QuotaCLIPrepared, any Error>) -> Void
    ) -> Task<Void, Never> {
        self.cancel()
        let pending = Operation(
            token: UUID(),
            kind: kind,
            targetID: target?.id,
            targetGeneration: target?.generation
        )
        self.statusKind = kind
        self.statusURL = url
        self.operation = pending
        self.status = "Connecting to selected client…"
        let work = Task {
            let result: Result<QuotaCLIPrepared, any Error>
            do {
                let prepared = try await reader.prepare(url, kind: kind)
                try Task.checkCancellation()
                result = .success(prepared)
            } catch { result = .failure(error) }
            completed(pending, result)
        }
        self.task = work
        return work
    }

    mutating func accepts(_ pending: Operation, connections: [UUID: QuotaConnectionState]) -> Bool {
        guard self.operation == pending else {
            return false
        }
        guard pending.isCurrent(connections) else {
            self.cancel()
            return false
        }
        return true
    }

    mutating func resolve(
        _ result: Result<QuotaCLIPrepared, any Error>,
        startedAt: Date,
        now: Date,
        policy: QuotaRefreshPolicy
    ) -> QuotaConnectionState? {
        do {
            let state = try QuotaConnectionState(
                prepared: result.get(),
                startedAt: startedAt,
                now: now,
                policy: policy
            )
            guard state.connection.clientBinding?.kind == self.operation?.kind else {
                throw QuotaFailure.invalidResponse
            }
            self.finish(nil)
            return state
        } catch {
            let message =
                error is CancellationError
                ? "Connection cancelled" : (error as? QuotaFailure ?? .invalidResponse).message
            self.finish(message)
            return nil
        }
    }

    func message(kind: QuotaClientKind, executable: URL?) -> String? {
        self.statusKind == kind && self.statusURL == executable ? self.status : nil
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
