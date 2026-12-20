import Foundation

enum QuotaAttemptEvent {
    case completed(Result<QuotaReading, QuotaFailure>)
    case timedOut
}

struct QuotaAttempt {
    struct Completion {
        let state: QuotaConnectionState?
        let revoke: Bool
        let followUp: Bool
    }

    let id: UUID
    let generation: UUID
    let startedAt: Date
    let policy: QuotaRefreshPolicy
    let read: Task<Void, Never>
    let timeout: Task<Void, Never>
    private(set) var isValid = true
    private(set) var queued = false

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
        self.policy = policy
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

    func queueing(for state: QuotaConnectionState) -> Self {
        var attempt = self
        attempt.queued =
            attempt.queued || !attempt.isValid || state.crossesReset(since: attempt.startedAt)
        return attempt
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
func timeoutAttempt(
    _ token: UUID,
    _ current: QuotaConnectionState?,
    _ attempts: inout [UUID: QuotaAttempt],
    _ now: Date
) -> QuotaConnectionState? {
    guard let id = attempts.first(where: { $0.value.id == token })?.key,
        var attempt = attempts[id],
        let state = attempt.timingOut(current, token: token, now: now, policy: attempt.policy)
    else {
        return nil
    }
    attempts[id] = attempt
    return state
}

@MainActor
func finishAttempt(
    _ token: UUID,
    _ result: Result<QuotaReading, QuotaFailure>,
    _ current: QuotaConnectionState?,
    _ attempts: inout [UUID: QuotaAttempt],
    _ now: Date
) -> QuotaAttempt.Completion {
    guard let id = attempts.first(where: { $0.value.id == token })?.key,
        let attempt = attempts[id]
    else {
        return QuotaAttempt.Completion(state: nil, revoke: false, followUp: false)
    }
    attempts.removeValue(forKey: id)
    attempt.timeout.cancel()
    let state = attempt.updating(current, result: result, now: now, policy: attempt.policy)
    return QuotaAttempt.Completion(
        state: state,
        revoke: state.map { !$0.canEnable } ?? false,
        followUp: attempt.queued
    )
}
