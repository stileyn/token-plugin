import Combine
import Foundation

@MainActor
final class DashboardModel: ObservableObject {
    @Published private var previewSnapshot: DashboardSnapshot
    let history: LocalHistoryCoordinator?
    let quota: QuotaCoordinator?
    private var quotaObservation: AnyCancellable?
    private var historyObservation: AnyCancellable?

    var snapshot: DashboardSnapshot {
        let local = self.history?.snapshot ?? self.previewSnapshot
        guard let quota = self.quota else {
            return local
        }
        return DashboardSnapshot(
            providers: quota.providers,
            periods: local.periods,
            headerPhrases: local.headerPhrases,
            accountUpdated: nil,
            accountPeriods: quota.accountPeriods
        )
    }

    var isRefreshing: Bool {
        (self.history?.isRefreshing ?? self.previewRefreshing)
            || (self.quota?.isRefreshing ?? false)
    }
    @Published private(set) var selection = DashboardSelection()
    @Published private(set) var subscriptionDragGeneration = 0
    @Published private var previewRefreshing = false
    private var refreshTask: Task<Void, Never>?
    private var isDraggingSubscription = false

    var accountLimitsEmptyState: AccountLimitsEmptyState {
        self.quota?.allSubscriptionsHidden == true ? .allHidden : .noConnections
    }

    init(snapshot: DashboardSnapshot) {
        self.previewSnapshot = snapshot
        self.history = nil
        self.quota = nil
    }

    init(history: LocalHistoryCoordinator, quota: QuotaCoordinator?) {
        self.previewSnapshot = .empty
        self.history = history
        self.quota = quota
        self.quotaObservation = quota?.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }
        self.historyObservation = history.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }
    }

    func openStatistics(
        for period: UsagePeriod,
        overviewScrollOffset: Double,
        invokingAnchorY: Double
    ) {
        _ = self.cancelSubscriptionDrag()
        self.selection.openStatistics(
            for: period,
            overviewScrollOffset: overviewScrollOffset,
            invokingAnchorY: invokingAnchorY
        )
    }

    func selectPeriod(_ period: UsagePeriod) {
        _ = self.cancelSubscriptionDrag()
        self.selection.select(period)
    }

    func selectScope(_ scope: UsageStatisticsScope) {
        _ = self.cancelSubscriptionDrag()
        self.selection.selectScope(scope)
    }

    func showOverview() {
        _ = self.cancelSubscriptionDrag()
        self.selection.showOverview()
    }

    func resetNavigation() {
        _ = self.cancelSubscriptionDrag()
        self.selection.reset()
    }

    func panelOpened() {
        self.history?.panelOpened()
        self.quota?.panelOpened()
    }

    func panelClosed() {
        _ = self.cancelSubscriptionDrag()
        self.history?.panelClosed()
        self.quota?.panelClosed()
    }

    func beginSubscriptionDrag() {
        self.isDraggingSubscription = true
    }

    func endSubscriptionDrag() {
        self.isDraggingSubscription = false
    }

    @discardableResult
    func cancelSubscriptionDrag() -> Bool {
        self.cancelSubscriptionDrag(dragButtonPressed: true)
    }

    @discardableResult
    func cancelSubscriptionDrag(dragButtonPressed: Bool) -> Bool {
        guard self.isDraggingSubscription else {
            return false
        }
        self.isDraggingSubscription = false
        self.subscriptionDragGeneration &+= 1
        return dragButtonPressed
    }

    func didWake() {
        self.history?.didWake()
        self.quota?.didWake()
    }

    func shutdown() {
        _ = self.cancelSubscriptionDrag()
        self.refreshTask?.cancel()
        self.refreshTask = nil
        self.previewRefreshing = false
        self.history?.shutdown()
        self.quota?.shutdown()
    }

    @discardableResult
    func refresh() -> Bool {
        let quotaStarted = self.quota?.refresh() ?? false
        if let history = self.history {
            let localStarted = history.refresh() != nil
            return localStarted || quotaStarted
        }
        #if DEBUG
            guard !self.isRefreshing else {
                return false
            }
            let delay =
                ProcessInfo.processInfo.environment["AGENT_USAGE_READER_DELAY_MS"].flatMap(Int.init)
                ?? 0
            let reader = SyntheticDashboardReader(delay: .milliseconds(delay))
            self.previewRefreshing = true
            self.refreshTask = Task { @MainActor in
                _ = await reader.read()
                guard !Task.isCancelled else {
                    return
                }
                self.previewRefreshing = false
                self.refreshTask = nil
            }
            return true
        #else
            return false
        #endif
    }
}
