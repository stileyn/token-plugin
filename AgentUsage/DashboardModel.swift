import Foundation

@MainActor
final class DashboardModel: ObservableObject {
    @Published private(set) var snapshot: DashboardSnapshot
    @Published private(set) var selection = DashboardSelection()
    @Published private(set) var isRefreshing = false
    private var refreshTask: Task<Void, Never>?

    init(snapshot: DashboardSnapshot) {
        self.snapshot = snapshot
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
        #if DEBUG
            guard !self.isRefreshing else {
                return false
            }
            let delay =
                ProcessInfo.processInfo.environment["AGENT_USAGE_READER_DELAY_MS"].flatMap(Int.init)
                ?? 0
            let reader = SyntheticDashboardReader(delay: .milliseconds(delay))
            self.isRefreshing = true
            self.refreshTask = Task { @MainActor in
                _ = await reader.read()
                guard !Task.isCancelled else {
                    return
                }
                self.isRefreshing = false
                self.refreshTask = nil
            }
            return true
        #else
            return false
        #endif
    }
}
