import SwiftUI
import Testing

@MainActor
struct DashboardBlockLayoutTests {
    func controller(
        model: DashboardModel,
        sizeCategory: ContentSizeCategory,
        colorScheme: ColorScheme,
        frames: @escaping ([String: CGRect]) -> Void
    ) -> NSHostingController<AnyView> {
        let view = DashboardView(
            model: model,
            onDismiss: { fatalError("Unused") },
            onDisplayChange: { fatalError("Unused") },
            onOpenSettings: { fatalError("Unused") },
            onOpenSubscriptions: { fatalError("Unused") }
        )
        .environment(\.sizeCategory, sizeCategory)
        .environment(\.colorScheme, colorScheme)
        .onPreferenceChange(DashboardLayoutFramePreferenceKey.self, perform: frames)
        return NSHostingController(rootView: AnyView(view))
    }

    func controller(
        model: DashboardModel,
        frames: @escaping ([String: CGRect]) -> Void
    ) -> NSHostingController<AnyView> {
        self.controller(
            model: model,
            sizeCategory: .large,
            colorScheme: .light,
            frames: frames
        )
    }

    func render(
        _ controller: NSHostingController<AnyView>,
        width: CGFloat,
        height: CGFloat
    ) {
        controller.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
    }

    private func frames(
        snapshot: DashboardSnapshot,
        width: CGFloat,
        height: CGFloat
    ) -> [String: CGRect] {
        var frames: [String: CGRect] = [:]
        let controller = self.controller(snapshot: snapshot) { newFrames in
            frames = newFrames
        }
        self.render(controller, width: width, height: height)
        return frames
    }

    private func controller(
        snapshot: DashboardSnapshot,
        frames: @escaping ([String: CGRect]) -> Void
    ) -> NSHostingController<AnyView> {
        self.controller(model: DashboardModel(snapshot: snapshot), frames: frames)
    }

    func assertOverview(_ frames: [String: CGRect]) throws {
        let ids = [
            "tokens-title",
            "period-day",
            "period-week",
            "period-month",
            "period-all",
            "period-day-value",
            "overview-detail-hint",
            "footer-actions",
            "dashboard-header",
            "overview-limits-updated",
        ]
        for id in ids {
            let frame = try #require(frames[id])
            #expect(!frame.isEmpty)
        }
        let tokens = try #require(frames["tokens-title"])
        let day = try #require(frames["period-day"])
        let week = try #require(frames["period-week"])
        let month = try #require(frames["period-month"])
        let all = try #require(frames["period-all"])
        let hint = try #require(frames["overview-detail-hint"])
        let actions = try #require(frames["footer-actions"])
        #expect(tokens.maxY <= min(day.minY, week.minY, month.minY))
        #expect(max(day.maxY, week.maxY, month.maxY) <= all.minY)
        #expect(all.maxY <= hint.minY)
        #expect(hint.maxY <= actions.minY)
        for id in [
            "period-detail",
            "statistics-page",
            "statistics-title",
            "statistics-scope",
            "statistics-back",
            "statistics-close",
            "period-range",
            "statistics-total-tokens",
            "local-statistics-body",
            "account-statistics-body",
            "account-report-coverage",
        ] {
            #expect(frames[id] == nil)
        }
    }

    @Test
    func coldEmptyOverviewHasOnlyOverviewContent() throws {
        let frames = self.frames(snapshot: .empty, width: PanelLayout.preferredWidth, height: 1_200)
        #expect(frames["quota-command-code-command-session"] == nil)
        try self.assertOverview(frames)
        #expect(DashboardSnapshot.empty.accountPeriods.today.confirmedTokens == nil)
    }

    @Test
    func populatedOverviewShowsOpeningTargetsTogether() throws {
        let frames = self.frames(
            snapshot: SyntheticDashboard.snapshot,
            width: PanelLayout.preferredWidth,
            height: 1_200
        )
        try self.assertOverview(frames)
        #expect(frames["quota-command-code-command-session"] != nil)
        let viewport = try #require(frames["dashboard-scroll-body"])
        let today = try #require(frames["period-day-value"])
        let week = try #require(frames["period-week"])
        #expect(viewport.contains(today))
        #expect(viewport.contains(week))
        #expect(SyntheticDashboard.snapshot.accountPeriods.today.confirmedTokens == 1_000)
    }

    @Test
    func constrainedOverviewKeepsContentInScrollOrder() throws {
        let frames = self.frames(
            snapshot: SyntheticDashboard.snapshot,
            width: PanelLayout.preferredWidth,
            height: 300
        )
        let viewport = try #require(frames["dashboard-scroll-body"])
        let actions = try #require(frames["footer-actions"])
        #expect(!viewport.isEmpty)
        #expect(viewport.maxY <= actions.minY)
        #expect(frames["statistics-page"] == nil)
        #expect(frames["statistics-title"] == nil)
        #expect(frames["tokens-title"] != nil)
        #expect(frames["overview-detail-hint"] != nil)
    }

    @Test
    func heightBelowFixedRegionsKeepsWholeOverviewReachable() throws {
        let frames = self.frames(snapshot: .empty, width: PanelLayout.preferredWidth, height: 100)
        let viewport = try #require(frames["dashboard-scroll-body"])
        let content = try #require(frames["dashboard-whole-panel-content"])
        let header = try #require(frames["dashboard-header"])
        let actions = try #require(frames["footer-actions"])
        #expect(!viewport.isEmpty)
        #expect(content.contains(header))
        #expect(content.contains(actions))
        #expect(frames["statistics-page"] == nil)
    }
}
