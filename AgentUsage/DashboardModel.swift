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
            accountPeriods: local.accountPeriods
        )
    }

    var isRefreshing: Bool {
        (self.history?.isRefreshing ?? self.previewRefreshing)
            || (self.quota?.isRefreshing ?? false)
    }
    @Published private(set) var selection = DashboardSelection()
    @Published private var previewRefreshing = false
    private var refreshTask: Task<Void, Never>?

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
        self.selection.openStatistics(
            for: period,
            overviewScrollOffset: overviewScrollOffset,
            invokingAnchorY: invokingAnchorY
        )
    }

    func selectPeriod(_ period: UsagePeriod) {
        self.selection.select(period)
    }

    func selectScope(_ scope: UsageStatisticsScope) {
        self.selection.selectScope(scope)
    }

    func showOverview() {
        self.selection.showOverview()
    }

    func resetNavigation() {
        self.selection.reset()
    }

    func panelOpened() {
        self.history?.panelOpened()
        self.quota?.panelOpened()
    }

    func panelClosed() {
        self.history?.panelClosed()
        self.quota?.panelClosed()
    }

    func didWake() {
        self.history?.didWake()
        self.quota?.didWake()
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
