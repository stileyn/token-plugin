import Foundation

enum QuotaCheckStatus: Equatable, Sendable {
    case idle
    case checking
    case ready
    case partial
    case failed(QuotaFailure)

    var text: String {
        switch self {
        case .idle:
            "Not checked"

        case .checking:
            "Checking limits…"

        case .ready:
            "Limits available"

        case .partial:
            "Partial limits"

        case .failed(let failure):
            failure.message
        }
    }
}

struct QuotaConnectionState: Identifiable, Sendable {
    private static let workspaceHintLength = 6
    let connection: QuotaConnection
    let subscriptionID: String
    var id: UUID { self.connection.id }
    var generation = UUID()
    var isEnabled: Bool
    var isReportsEnabled: Bool
    var requiresVerification: Bool
    var isVisible = true
    var savedKey: QuotaSavedKey?
    var plan: String?
    var windows: [QuotaWindowState] = []
    var lastSuccess: Date?
    var lastSuccessfulCheck: Date?
    var lastCheck: Date?
    var retryAt: Date?
    var reportRetryAt: Date?
    var lastReportRetrieval: Date?
    var reportFailure: QuotaFailure?
    var status = QuotaCheckStatus.idle

    var canEnable: Bool { !self.requiresVerification && self.connection.isVerified }
    var isEligible: Bool { self.isEnabled && self.isVisible && self.canEnable }
    var needsResetCheck: Bool { self.windows.contains(where: \.needsCheck) }

    var statusText: String {
        if !self.isVisible {
            return "Hidden"
        }
        if !self.canEnable {
            return "Connection required"
        }
        if !self.isEnabled {
            return "Limit checks off"
        }
        if self.status == .ready, self.windows.isEmpty {
            return self.connection.clientBinding?.kind == .openCode
                ? "No Go allowance reported" : "Limits unavailable"
        }
        return self.status.text
    }

    var reportStatusText: String {
        if !self.isVisible {
            return "Account reports paused while hidden"
        }
        if !self.canEnable {
            return "Account reports require a verified connection"
        }
        if !self.isReportsEnabled {
            return "Account reports off"
        }
        if let failure = self.reportFailure {
            return "Account reports on · " + failure.message
        }
        if let retrieval = self.lastReportRetrieval {
            let formatted = retrieval.formatted(date: .abbreviated, time: .shortened)
            return "Account reports on · Last retrieved \(formatted)"
        }
        return "Account reports on · Awaiting first report"
    }

    var workspaceHint: String? {
        if self.connection.apiBinding != nil {
            guard self.canEnable, let identity = self.connection.verifiedIdentity else {
                return nil
            }
            let account = identity.accountID.dropFirst().suffix(Self.workspaceHintLength)
            let workspace =
                identity.workspaceID.map { value in
                    " · Workspace …" + value.dropFirst().suffix(Self.workspaceHintLength)
                } ?? ""
            return (account.isEmpty ? "Account verified" : "Account …" + account) + workspace
        }
        guard self.canEnable, let workspace = self.connection.verifiedIdentity?.workspaceID else {
            return nil
        }
        let suffix = workspace.dropFirst().suffix(Self.workspaceHintLength)
        return suffix.isEmpty ? "Client workspace verified" : "Client workspace …" + suffix
    }

    func isEligibleForReports(at now: Date, force: Bool, freshness: TimeInterval) -> Bool {
        guard self.isVisible, self.canEnable, self.isReportsEnabled,
            self.reportRetryAt.map({ $0 <= now }) ?? true
        else {
            return false
        }
        return force
            || self.lastReportRetrieval.map { now.timeIntervalSince($0) >= freshness } ?? true
    }

    mutating func acceptReport(
        _ result: Result<AccountReportReading, QuotaFailure>,
        store: QuotaReportStore,
        now: Date,
        retrySeconds: TimeInterval
    ) {
        switch result {
        case .success(let reading):
            guard reading.identity == self.connection.expectedIdentity,
                let merged = AccountReportCache(
                    reading: reading,
                    previous: store.cache(for: self.connection)
                ),
                store.save(merged, for: self.connection)
            else {
                self.rejectReport(.invalidResponse, now: now, retrySeconds: retrySeconds)
                return
            }
            self.lastReportRetrieval = reading.observedAt
            self.reportFailure = nil
            self.reportRetryAt = nil

        case .failure(let failure):
            self.rejectReport(failure, now: now, retrySeconds: retrySeconds)
        }
    }

    private mutating func rejectReport(
        _ failure: QuotaFailure,
        now: Date,
        retrySeconds: TimeInterval
    ) {
        self.reportFailure = failure
        self.reportRetryAt = now.addingTimeInterval(retrySeconds)
    }

    init(connection: QuotaConnection, isEnabled: Bool) {
        self.init(connection: connection, isEnabled: isEnabled, isReportsEnabled: false)
    }

    init(connection: QuotaConnection, isEnabled: Bool, isReportsEnabled: Bool) {
        self.connection = connection
        self.subscriptionID =
            (QuotaSubscriptionID(connection: connection) ?? .ephemeral(UUID())).token
        self.isEnabled = isEnabled && connection.isVerified
        self.isReportsEnabled = isReportsEnabled && connection.isVerified
        self.requiresVerification = !connection.isVerified
    }

    init(
        prepared: QuotaPrepared,
        startedAt: Date,
        now: Date,
        policy: QuotaRefreshPolicy
    ) throws {
        let binding = prepared.binding
        self.init(
            connection: QuotaConnection(
                id: UUID(),
                name: binding.name,
                disclosure: binding.disclosure,
                fallback: binding.fallback,
                expectedIdentity: prepared.reading.identity,
                verifiedIdentity: prepared.reading.identity,
                binding: binding
            ),
            isEnabled: true
        )
        try self.accept(prepared.reading, startedAt: startedAt, now: now, policy: policy)
        self.savedKey = prepared.savedKey
    }

    @discardableResult
    mutating func beginCheck() -> Self {
        for index in self.windows.indices { self.windows[index].needsCheck = false }
        self.status = .checking
        return self
    }

    mutating func clear() {
        self.plan = nil
        self.windows = []
        self.lastSuccess = nil
        self.lastSuccessfulCheck = nil
        self.lastCheck = nil
        self.reportRetryAt = nil
        self.lastReportRetrieval = nil
        self.reportFailure = nil
        self.status = .idle
    }

    mutating func expire(at now: Date) {
        for index in self.windows.indices { self.windows[index].expire(at: now) }
    }

    mutating func accept(
        _ reading: QuotaReading,
        startedAt: Date,
        now: Date,
        policy: QuotaRefreshPolicy
    ) throws {
        guard self.connection.isVerified, reading.identity == self.connection.expectedIdentity
        else {
            throw QuotaFailure.authenticationRequired
        }
        try reading.validate(maximumWindows: policy.maximumWindows, now: now)
        guard self.lastSuccess.map({ reading.observedAt >= $0 }) ?? true else {
            throw QuotaFailure.invalidResponse
        }
        var next = self
        next.expire(at: now)
        if let previousPlan = next.plan, let nextPlan = reading.plan, previousPlan != nextPlan {
            next.windows = next.windows.filter { $0.pendingCutoff != nil }
        }
        next.plan = reading.plan
        next.reconcile(reading, startedAt: startedAt, now: now, policy: policy)
        guard next.windows.count <= policy.maximumWindows else {
            throw QuotaFailure.invalidResponse
        }
        next.lastSuccess = reading.observedAt
        next.lastSuccessfulCheck = now
        next.lastCheck = now
        next.retryAt = nil
        next.status = reading.isComplete ? .ready : .partial
        self = next
    }

    mutating func fail(_ failure: QuotaFailure, now: Date, policy: QuotaRefreshPolicy) {
        if failure == .authenticationRequired {
            self.clear()
            self.isEnabled = false
            self.isReportsEnabled = false
            self.requiresVerification = true
            self.generation = UUID()
        }
        self.expire(at: now)
        if failure == .planChanged {
            self.plan = nil
            self.windows = self.windows.filter { $0.pendingCutoff != nil }
        }
        for index in self.windows.indices { self.windows[index].isStale = true }
        self.status = .failed(failure)
        self.lastCheck = now
        let fallback = now.addingTimeInterval(policy.retrySeconds)
        if case .rateLimited(let deadline) = failure, deadline.timeIntervalSince1970.isFinite {
            self.retryAt = max(fallback, deadline)
        } else {
            self.retryAt = fallback
        }
    }

    func shouldCheck(at now: Date, force: Bool, policy: QuotaRefreshPolicy) -> Bool {
        guard self.isEligible, self.retryAt.map({ $0 <= now }) ?? true else {
            return false
        }
        return force || self.needsResetCheck
            || self.lastCheck.map { now.timeIntervalSince($0) >= policy.refreshSeconds } ?? true
    }

    func crossesReset(since startedAt: Date) -> Bool {
        self.windows.contains { window in
            window.needsCheck && window.pendingCutoff.map { startedAt < $0 } ?? false
        }
    }

    private mutating func reconcile(
        _ reading: QuotaReading,
        startedAt: Date,
        now: Date,
        policy: QuotaRefreshPolicy
    ) {
        let ids = Set(reading.windows.map(\.id))
        self.windows = self.windows.compactMap { old in
            guard !ids.contains(old.id) else {
                return old
            }
            let confirmed = self.canConfirm(
                old,
                startedAt: startedAt,
                observedAt: reading.observedAt
            )
            if reading.isComplete, confirmed {
                return nil
            }
            var retained = old
            retained.isStale = true
            return retained
        }
        for incoming in reading.windows {
            let index = self.windows.firstIndex { $0.id == incoming.id }
            if let index {
                let prior = self.windows[index]
                guard self.canConfirm(prior, startedAt: startedAt, observedAt: reading.observedAt)
                else {
                    continue
                }
            }
            var fresh = QuotaWindowState(incoming)
            fresh.expire(at: now)
            if let cutoff = fresh.pendingCutoff, startedAt >= cutoff { fresh.needsCheck = false }
            fresh.isStale = now.timeIntervalSince(reading.observedAt) >= policy.refreshSeconds
            if let index { self.windows[index] = fresh } else { self.windows.append(fresh) }
        }
    }

    private func canConfirm(_ window: QuotaWindowState, startedAt: Date, observedAt: Date) -> Bool {
        window.pendingCutoff.map { startedAt >= $0 && observedAt >= $0 } ?? true
    }
}
