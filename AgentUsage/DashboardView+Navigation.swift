import SwiftUI

extension DashboardView {
    func restoreOverview(using proxy: ScrollViewProxy) {
        let selection = self.model.selection
        let token = selection.overviewRestoration
        guard token > 0, self.currentOverviewRestorationToken != token,
            let period = selection.invokingPeriod
        else {
            return
        }
        let target = "overview-period-\(period.rawValue)"
        let anchor = UnitPoint(x: DashboardMetrics.centerAnchor, y: selection.invokingAnchorY)
        DispatchQueue.main.async {
            guard self.model.selection.overviewRestoration == token,
                self.model.selection.page == .overview
            else {
                return
            }
            proxy.scrollTo(target, anchor: anchor)
            self.currentOverviewRestorationToken = token
        }
    }

    func openStatistics(for period: UsagePeriod, controlFrame: CGRect?) {
        let anchorY: Double
        if let controlFrame, self.currentOverviewViewportHeight > 0 {
            anchorY = OverviewScrollRestoration.anchorY(
                controlFrame: controlFrame,
                viewportHeight: self.currentOverviewViewportHeight
            )
        } else {
            anchorY = DashboardMetrics.defaultInvokingAnchor
        }
        self.model.openStatistics(
            for: period,
            overviewScrollOffset: self.currentOverviewScrollOffset,
            invokingAnchorY: anchorY
        )
    }

    func reportScrollAreaRemoval() {
        #if DEBUG
            OpeningProbe.shared.scrollAreaRemoved()
        #endif
    }

    func updateMinimumControlHeight(_ height: CGFloat) {
        self.currentMinimumControlHeight = height
    }

    func reportScrollArea(_ proxy: GeometryProxy) {
        #if DEBUG
            OpeningProbe.shared.scrollAreaPresented(proxy.frame(in: .global))
        #endif
    }

    func reportRefreshState() {
        #if DEBUG
            OpeningProbe.shared.refreshStateChanged(self.model.isRefreshing)
        #endif
    }
}
