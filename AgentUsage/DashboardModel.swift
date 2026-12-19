import Combine
import Foundation

@MainActor
final class DashboardModel: ObservableObject {
    @Published private var previewSnapshot: DashboardSnapshot
    let history: LocalHistoryCoordinator?
    private var historyObservation: AnyCancellable?

    var snapshot: DashboardSnapshot {
        self.history?.snapshot ?? self.previewSnapshot
    }

    var isRefreshing: Bool {
        self.history?.isRefreshing ?? self.previewRefreshing
    }
    @Published private(set) var selection = DashboardSelection()
    @Published private var previewRefreshing = false
    private var refreshTask: Task<Void, Never>?

    init(snapshot: DashboardSnapshot) {
        self.previewSnapshot = snapshot
        self.history = nil
    }

    init(history: LocalHistoryCoordinator) {
        self.previewSnapshot = .empty
        self.history = history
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

    @discardableResult
    func refresh() -> Bool {
        if let history = self.history {
            return history.refresh() != nil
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
