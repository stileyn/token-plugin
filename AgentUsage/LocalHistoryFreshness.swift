struct LocalHistoryRefreshPolicy: Sendable {
    private static let visibleSeconds = 60
    static let standard = Self(visibleInterval: .seconds(Self.visibleSeconds))
    let visibleInterval: Duration
}

struct LocalHistoryFreshness {
    enum Work {
        case idle
        case reading
        case projecting
        case selection
    }

    let policy: LocalHistoryRefreshPolicy
    var work = Work.idle
    var lastRead: ContinuousClock.Instant?
    var wakePending = false
    var isWakeRead = false

    var needsRead: Bool {
        guard let lastRead else {
            return true
        }
        return lastRead.duration(to: .now) >= self.policy.visibleInterval
    }

    func delay(at now: ContinuousClock.Instant) -> Duration {
        guard let lastRead else {
            return self.policy.visibleInterval
        }
        let remaining = self.policy.visibleInterval - lastRead.duration(to: now)
        return remaining > .zero ? remaining : self.policy.visibleInterval
    }

    mutating func finish() {
        self.work = .idle
        self.isWakeRead = false
    }
}

extension LocalHistoryCoordinator {
    @discardableResult
    func refresh() -> Task<Void, Never>? {
        self.startRead(wake: false)
    }

    @discardableResult
    func didWake() -> Task<Void, Never>? {
        if self.freshness.work == .selection {
            self.freshness.wakePending = true
            return nil
        }
        guard !self.freshness.isWakeRead || self.freshness.work != .reading else {
            return nil
        }
        return self.startRead(wake: true)
    }

    func panelOpened() {
        self.panelClosed()
        self.refreshIfNeeded()
        self.visibleTask = Task { [weak self] in
            do {
                while !Task.isCancelled {
                    guard let delay = self?.freshness.delay(at: .now) else {
                        return
                    }
                    try await Task.sleep(for: delay)
                    guard let self else {
                        return
                    }
                    self.refreshIfNeeded()
                }
            } catch {
                return
            }
        }
    }

    func panelClosed() {
        self.visibleTask?.cancel()
        self.visibleTask = nil
    }

    func resumePendingWake() {
        if self.freshness.wakePending { _ = self.didWake() }
    }

    private func refreshIfNeeded() {
        if self.freshness.needsRead {
            _ = self.refresh()
        } else {
            _ = self.calendarChanged()
        }
    }
}
