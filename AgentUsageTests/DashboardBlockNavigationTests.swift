import SwiftUI
import Testing

@MainActor
struct DashboardBlockNavigationTests {
    private let harness = DashboardBlockLayoutTests()

    private func controller(
        model: DashboardModel,
        sizeCategory: ContentSizeCategory,
        colorScheme: ColorScheme,
        frames: @escaping ([String: CGRect]) -> Void
    ) -> NSHostingController<AnyView> {
        self.harness.controller(
            model: model,
            sizeCategory: sizeCategory,
            colorScheme: colorScheme,
            frames: frames
        )
    }

    private func render(
        _ controller: NSHostingController<AnyView>,
        width: CGFloat,
        height: CGFloat
    ) {
        self.harness.render(controller, width: width, height: height)
    }

    private func assertLocalNavigationFrames(
        _ frames: [String: CGRect],
        scheme: ColorScheme
    ) {
        for id in [
            "statistics-page",
            "statistics-title",
            "statistics-scope",
            "statistics-back",
            "statistics-close",
            "statistics-chrome",
            "local-statistics-body",
            "period-range",
            "statistics-total-tokens",
            "statistics-total-requests",
            "statistics-period-day",
            "model-a-command-row",
        ] {
            #expect(frames[id] != nil, "\(scheme) \(id)")
        }
        for id in [
            "tokens-title",
            "period-day",
            "period-day-value",
            "overview-detail-hint",
            "footer-actions",
            "account-statistics-body",
            "account-report-coverage",
            "account-report-opencode-go",
            "account-model-c-row",
        ] {
            #expect(frames[id] == nil, "\(scheme) \(id)")
        }
    }

    private func assertAccountNavigationFrames(
        _ frames: [String: CGRect],
        scheme: ColorScheme
    ) {
        for id in [
            "statistics-page",
            "statistics-title",
            "statistics-scope",
            "account-statistics-body",
            "account-report-coverage",
            "account-report-opencode-go",
            "account-report-codex",
            "account-statistics-status",
            "account-model-c-row",
        ] {
            #expect(frames[id] != nil, "\(scheme) account \(id)")
        }
        for id in [
            "local-statistics-body",
            "local-statistics-status",
            "provider-command-code-row",
            "model-a-command-row",
            "model-b-codex-row",
            "tokens-title",
        ] {
            #expect(frames[id] == nil, "\(scheme) account \(id)")
        }
    }

    private func assertReturnedOverview(_ frames: [String: CGRect]) throws {
        try self.harness.assertOverview(frames)
        #expect(frames["statistics-page"] == nil)
        #expect(frames["statistics-title"] == nil)
        #expect(frames["local-statistics-body"] == nil)
        #expect(frames["account-statistics-body"] == nil)
    }

    @Test
    func navigationUsesCurrentFramesForPositiveAndNegativeChecks() throws {
        for scheme in [ColorScheme.light, .dark] {
            var frames: [String: CGRect] = [:]
            let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
            let controller = self.controller(
                model: model,
                sizeCategory: .large,
                colorScheme: scheme
            ) { newFrames in
                frames = newFrames
            }
            self.render(controller, width: PanelLayout.preferredWidth, height: 1_200)
            try self.harness.assertOverview(frames)

            model.openStatistics(for: .today, overviewScrollOffset: 64, invokingAnchorY: 0.5)
            self.render(controller, width: PanelLayout.preferredWidth, height: 1_200)
            self.assertLocalNavigationFrames(frames, scheme: scheme)

            model.selectScope(.allDevices)
            self.render(controller, width: PanelLayout.preferredWidth, height: 1_200)
            self.assertAccountNavigationFrames(frames, scheme: scheme)

            model.selectPeriod(.thirtyDays)
            self.render(controller, width: PanelLayout.preferredWidth, height: 1_200)
            #expect(model.selection.scope == .allDevices)
            #expect(frames["statistics-period-month"] != nil)
            #expect(frames["account-statistics-body"] != nil)

            model.selectScope(.thisMac)
            self.render(controller, width: PanelLayout.preferredWidth, height: 1_200)
            #expect(model.selection.period == .thirtyDays)
            #expect(frames["local-statistics-body"] != nil)
            #expect(frames["account-statistics-body"] == nil)
            #expect(frames["account-report-coverage"] == nil)
            #expect(frames["model-a-command-row"] != nil)

            model.showOverview()
            self.render(controller, width: PanelLayout.preferredWidth, height: 1_200)
            try self.assertReturnedOverview(frames)
        }
    }
    @Test
    func scopeSelectorKeepsOneControlHeightAtNarrowAndNormalWidths() throws {
        for scheme in [ColorScheme.light, .dark] {
            for scope in UsageStatisticsScope.allCases {
                var frames: [String: CGRect] = [:]
                let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
                model.openStatistics(for: .today, overviewScrollOffset: 0, invokingAnchorY: 0.5)
                model.selectScope(scope)
                let controller = self.controller(
                    model: model,
                    sizeCategory: .large,
                    colorScheme: scheme
                ) { frames = $0 }
                self.render(controller, width: PanelLayout.preferredWidth, height: 900)
                let normal = try #require(frames["statistics-scope"])
                self.render(controller, width: 240, height: 900)
                let narrow = try #require(frames["statistics-scope"])
                let panel = try #require(frames["dashboard-panel"])
                #expect(!normal.isEmpty)
                #expect(!narrow.isEmpty)
                #expect(narrow.height <= normal.height + 0.5)
                #expect(narrow.minX >= panel.minX)
                #expect(narrow.maxX <= panel.maxX)
                #expect(model.selection.scope == scope)
                print(
                    "SCOPE_LAYOUT \(scheme) \(scope) normalHeight=\(normal.height) narrowHeight=\(narrow.height)"
                )
            }
        }
    }
}
