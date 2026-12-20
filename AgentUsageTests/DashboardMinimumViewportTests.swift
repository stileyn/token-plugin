import SwiftUI
import Testing

@MainActor
struct DashboardMinimumViewportTests {
    private func controller(
        snapshot: DashboardSnapshot,
        frames: @escaping ([String: CGRect]) -> Void
    ) -> NSHostingController<AnyView> {
        let model = DashboardModel(snapshot: snapshot)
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

    private func detailSnapshot() -> DashboardSnapshot {
        let rows = (0..<8).map { index in
            ModelUsage(
                id: "detail-row-\(index)",
                name: "Synthetic Detail Model \(index) With Extended Long Name",
                route: "Command Code via OpenCode extended synthetic route \(index)",
                requests: 1,
                tokens: 120
            )
        }
        let usage = PeriodUsage(
            requests: rows.count,
            tokens: rows.count * 120,
            dateRange: "Jan 12, 2026",
            rows: rows,
            providers: [
                ProviderPeriodUsage(
                    id: "provider-detail",
                    name: "Synthetic Provider",
                    source: "Local synthetic source",
                    requests: rows.count,
                    tokens: rows.count * 120
                )
            ]
        )
        return DashboardSnapshot(
            providers: SyntheticDashboard.snapshot.providers,
            periods: PeriodSnapshots(
                today: usage,
                sevenDays: usage,
                thirtyDays: usage,
                allTime: usage
            ),
            headerPhrases: SyntheticDashboard.snapshot.headerPhrases,
            accountUpdated: "10:35"
        )
    }

    @Test
    func bodyCandidateRequiresOneWholeControl() throws {
        var frames: [String: CGRect] = [:]
        let controller = self.controller(snapshot: SyntheticDashboard.snapshot) { newFrames in
            frames = newFrames
        }
        self.render(controller, width: PanelLayout.preferredWidth, height: 350)
        let viewport = try #require(frames["dashboard-scroll-body"])
        let control = try #require(frames["period-day"])
        let fixed = 350 - viewport.height
        let boundary = fixed + control.height

        self.render(controller, width: PanelLayout.preferredWidth, height: boundary)
        let exact = try #require(frames["dashboard-scroll-body"])
        #expect(frames["dashboard-whole-panel-content"] == nil)
        #expect(exact.height >= control.height)

        self.render(controller, width: PanelLayout.preferredWidth, height: boundary - 1)
        #expect(frames["dashboard-whole-panel-content"] != nil)

        self.render(controller, width: PanelLayout.preferredWidth, height: 350)
        let restored = try #require(frames["dashboard-scroll-body"])
        #expect(frames["dashboard-whole-panel-content"] == nil)
        #expect(restored.height >= control.height)
    }

    @Test
    func coldEmptyOverviewHasNoDetailOrAccountTargets() {
        var frames: [String: CGRect] = [:]
        let controller = self.controller(snapshot: .empty) { newFrames in
            frames = newFrames
        }
        self.render(controller, width: PanelLayout.preferredWidth, height: 1_200)
        for id in [
            "tokens-title",
            "period-day",
            "period-week",
            "period-month",
            "period-all",
            "overview-detail-hint",
            "footer-actions",
        ] {
            #expect(frames[id] != nil)
        }
        for id in [
            "period-detail",
            "period-detail-viewport",
            "statistics-page",
            "statistics-title",
            "statistics-scope",
            "statistics-back",
            "statistics-close",
            "local-statistics-body",
            "account-statistics-body",
            "account-report-coverage",
            "statistics-period-day",
        ] {
            #expect(frames[id] == nil)
        }
    }

    @Test
    func configuredProvidersDoNotAddAccountHistoryToOverview() {
        var frames: [String: CGRect] = [:]
        let controller = self.controller(snapshot: SyntheticDashboard.snapshot) { newFrames in
            frames = newFrames
        }
        self.render(controller, width: PanelLayout.preferredWidth, height: 1_200)
        for id in ["tokens-title", "overview-detail-hint", "quota-command-code-command-session"] {
            #expect(frames[id] != nil)
        }
        for id in [
            "period-detail",
            "statistics-page",
            "statistics-scope",
            "statistics-title",
            "account-report-coverage",
            "account-statistics-body",
            "local-statistics-body",
        ] {
            #expect(frames[id] == nil)
        }
    }

    @Test
    func statisticsDetailFallbackUsesTheActualRowHeight() throws {
        var frames: [String: CGRect] = [:]
        let model = DashboardModel(snapshot: self.detailSnapshot())
        model.openStatistics(
            for: .today,
            overviewScrollOffset: 0,
            invokingAnchorY: 0.5
        )
        let view = DashboardView(
            model: model,
            onDismiss: { fatalError("Unused") },
            onDisplayChange: { fatalError("Unused") },
            onOpenSettings: { fatalError("Unused") },
            onOpenSubscriptions: { fatalError("Unused") }
        )
        .environment(\.sizeCategory, ContentSizeCategory.large)
        .onPreferenceChange(DashboardLayoutFramePreferenceKey.self) { newFrames in
            frames = newFrames
        }
        let controller = NSHostingController(rootView: AnyView(view))

        self.render(controller, width: 240, height: 600)
        let viewport = try #require(frames["statistics-detail-viewport"])
        let row = try #require(frames["detail-row-0-row"])
        let control = try #require(frames["statistics-period-day"])
        #expect(row.height > control.height)
        #expect(viewport.height >= row.height)
        let fixed = 600 - viewport.height
        let boundary = fixed + row.height

        self.render(controller, width: 240, height: boundary)
        let exact = try #require(frames["statistics-detail-viewport"])
        #expect(frames["statistics-whole-page"] == nil)
        #expect(exact.height >= row.height)

        self.render(controller, width: 240, height: boundary - 1)
        #expect(frames["statistics-whole-page"] != nil)
        #expect(frames["statistics-detail-viewport"] == nil)
        #expect(frames["statistics-page"] != nil)
        #expect(frames["detail-row-0-row"] != nil)

        self.render(controller, width: 240, height: 600)
        let restored = try #require(frames["statistics-detail-viewport"])
        #expect(frames["statistics-whole-page"] == nil)
        #expect(restored.height >= row.height)
        #expect(frames["statistics-period-day"] != nil)
    }
}
