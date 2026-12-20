import SwiftUI
import Testing

@MainActor
struct DashboardLayoutTransitionTests {
    private func controller(
        model: DashboardModel,
        frames: @escaping ([String: CGRect]) -> Void
    ) -> NSHostingController<AnyView> {
        let view = DashboardView(
            model: model,
            onDismiss: { fatalError("Unused") },
            onDisplayChange: { fatalError("Unused") },
            onOpenSettings: { fatalError("Unused") },
            onOpenSubscriptions: { fatalError("Unused") }
        )
        .environment(\.sizeCategory, ContentSizeCategory.large)
        .onPreferenceChange(DashboardLayoutFramePreferenceKey.self, perform: frames)
        return NSHostingController(rootView: AnyView(view))
    }

    private func render(
        _ controller: NSHostingController<AnyView>,
        height: CGFloat
    ) {
        controller.view.frame = CGRect(
            x: 0,
            y: 0,
            width: PanelLayout.preferredWidth,
            height: height
        )
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    @Test
    func overviewReturnsToInlineWithoutRetainingStaleBounds() throws {
        var frames: [String: CGRect] = [:]
        let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        let controller = self.controller(model: model) { frames = $0 }

        self.render(controller, height: 350)
        let shortViewport = try #require(frames["dashboard-scroll-body"])
        #expect(!shortViewport.isEmpty)
        #expect(frames["tokens-title"] != nil)
        #expect(frames["period-detail"] == nil)
        #expect(frames["statistics-page"] == nil)
        #expect(frames["statistics-title"] == nil)

        self.render(controller, height: 1_200)
        let inlineViewport = try #require(frames["dashboard-scroll-body"])
        let today = try #require(frames["period-day-value"])
        let week = try #require(frames["period-week"])
        #expect(inlineViewport.contains(today))
        #expect(inlineViewport.contains(week))
        #expect(frames["tokens-title"] != nil)
        #expect(frames["overview-detail-hint"] != nil)
        #expect(frames["statistics-page"] == nil)
        #expect(frames["statistics-title"] == nil)
    }

    @Test
    func backRestoresInvokingPeriodAndNavigationState() async throws {
        var frames: [String: CGRect] = [:]
        let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        let controller = self.controller(model: model) { frames = $0 }
        self.render(controller, height: 300)

        model.openStatistics(
            for: .allTime,
            overviewScrollOffset: 240,
            invokingAnchorY: 0.8
        )
        self.render(controller, height: 300)
        #expect(model.selection.page == .statistics)
        #expect(model.selection.invokingPeriod == .allTime)
        #expect(model.selection.overviewScrollOffset == 240)
        #expect(model.selection.invokingAnchorY == 0.8)
        #expect(frames["statistics-page"] != nil)
        #expect(frames["statistics-title"] != nil)
        #expect(frames["statistics-scope"] != nil)
        #expect(frames["local-statistics-body"] != nil)
        #expect(frames["tokens-title"] == nil)
        #expect(frames["period-day"] == nil)

        model.selectScope(.allDevices)
        model.selectPeriod(.sevenDays)
        self.render(controller, height: 300)
        #expect(model.selection.page == .statistics)
        #expect(model.selection.invokingPeriod == .allTime)
        #expect(model.selection.period == .sevenDays)
        #expect(model.selection.scope == .allDevices)
        #expect(frames["statistics-period-week"] != nil)
        #expect(frames["account-statistics-body"] != nil)
        #expect(frames["account-report-coverage"] != nil)
        #expect(frames["local-statistics-body"] == nil)

        model.showOverview()
        self.render(controller, height: 300)
        try await Task.sleep(for: .milliseconds(50))
        self.render(controller, height: 300)
        #expect(model.selection.page == .overview)
        #expect(model.selection.invokingPeriod == .allTime)
        #expect(model.selection.overviewScrollOffset == 240)
        #expect(model.selection.invokingAnchorY == 0.8)
        #expect(frames["tokens-title"] != nil)
        #expect(frames["overview-detail-hint"] != nil)
        #expect(frames["statistics-page"] == nil)
        #expect(frames["statistics-title"] == nil)
        #expect(frames["account-statistics-body"] == nil)
        let viewport = try #require(frames["dashboard-scroll-body"])
        let allTime = try #require(frames["period-all"])
        #expect(!viewport.isEmpty)
        #expect(!allTime.isEmpty)
    }

    @Test
    func closingFromStatisticsResetsNavigationForReopen() {
        let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        model.openStatistics(
            for: .allTime,
            overviewScrollOffset: 240,
            invokingAnchorY: 0.8
        )
        model.selectScope(.allDevices)
        model.selectPeriod(.thirtyDays)
        model.resetNavigation()
        #expect(model.selection == DashboardSelection())
        #expect(model.selection.page == .overview)
        #expect(model.selection.period == .today)
        #expect(model.selection.scope == .thisMac)
        #expect(model.selection.invokingPeriod == nil)
        #expect(model.selection.overviewScrollOffset == 0)
        #expect(model.selection.overviewRestoration == 0)
    }
}
