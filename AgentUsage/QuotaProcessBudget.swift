import Foundation
import os

final class QuotaProcessBudget {
    let policy: QuotaProcessPolicy
    private let cancellation: OSAllocatedUnfairLock<Bool>
    private let deadline: ContinuousClock.Instant
    private var bytes = 0
    private var frames = 0

    init(
        policy: QuotaProcessPolicy,
        deadline: ContinuousClock.Instant,
        cancellation: OSAllocatedUnfairLock<Bool>
    ) {
        precondition(policy.isValid)
        self.policy = policy
        self.cancellation = cancellation
        self.deadline = deadline
    }

    func check() throws {
        guard !self.cancellation.withLock({ $0 }) else { throw CancellationError() }
        guard ContinuousClock.now < self.deadline else { throw QuotaFailure.timedOut }
    }

    func consume(_ count: Int) throws {
        try self.check()
        guard count >= 0, count <= self.policy.maximumOutputBytes - self.bytes else {
            throw QuotaFailure.invalidResponse
        }
        self.bytes += count
    }

    func frame() throws {
        try self.check()
        guard self.frames < self.policy.maximumFrames else { throw QuotaFailure.invalidResponse }
        self.frames += 1
    }
}
