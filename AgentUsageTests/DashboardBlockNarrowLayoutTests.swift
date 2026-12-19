import SwiftUI
import Testing

@MainActor
struct DashboardBlockNarrowLayoutTests {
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

    private func localUsage() -> PeriodUsage {
        let rows = (0..<6).map { index in
            ModelUsage(
                id: "long-model-\(index)",
                name: "Synthetic Model \(index) With Extended Long Name",
                route: "Command Code via OpenCode synthetic extended route \(index) "
                    + "with additional descriptive suffix",
                requests: 4_125_000,
                tokens: 4_561_234_567
            )
        }
        return PeriodUsage(
            requests: 4_125_000,
            tokens: 4_561_234_567,
            dateRange: "Synthetic local range · Dec 1, 2025 – Jan 12, 2026",
            rows: rows,
            providers: [
                ProviderPeriodUsage(
                    id: "provider-long",
                    name: "Synthetic Local Provider With A Long Name",
                    source: "Local synthetic source",
                    requests: 4_125_000,
                    tokens: 4_561_234_567
                )
            ]
        )
    }

    private func accountUsage() -> AccountPeriodUsage {
        let rows = (0..<2).map { index in
            ModelUsage(
                id: "account-model-long-\(index)",
                name: "Account Model \(index) With Extended Name",
                route: "Command Code via OpenCode account route with extended suffix",
                requests: 4_125_000,
                tokens: 4_561_234_567
            )
        }
        return AccountPeriodUsage(
            dateRange: "Synthetic UTC range · Dec 1, 2025 – Jan 12, 2026",
            confirmedTokens: 4_561_234_567,
            isLowerBound: true,
            reportedRequests: 4_125_000,
            requestsArePartial: true,
            reportsReceived: 2,
            reportsEligible: 4,
            status: "Partial · Cached report included; pending report excluded",
            providers: [
                AccountProviderReport(
                    id: "command-code",
                    name: "Command Code",
                    kind: "Billing cycle",
                    summary: "4,125 tokens · 18 requests",
                    detail: "Since Jan 1 · Separate from the selected period",
                    updated: "Current cycle · Retrieved 10:30",
                    limitsProviderID: "command-code"
                )
            ],
            rows: rows
        )
    }

    private func longSnapshot() -> DashboardSnapshot {
        let local = self.localUsage()
        let account = self.accountUsage()
        return DashboardSnapshot(
            providers: SyntheticDashboard.snapshot.providers,
            periods: PeriodSnapshots(
                today: local,
                sevenDays: local,
                thirtyDays: local,
                allTime: local
            ),
            headerPhrases: SyntheticDashboard.snapshot.headerPhrases,
            accountUpdated: "10:35",
            accountPeriods: AccountPeriodSnapshots(
                today: account,
                sevenDays: account,
                thirtyDays: account,
                allTime: account
            )
        )
    }

    private func assertRow(
        _ id: String,
        in frames: [String: CGRect],
        panel: CGRect
    ) throws {
        let row = try #require(frames["\(id)-row"])
        let name = try #require(frames["\(id)-name"])
        let route = try #require(frames["\(id)-route"])
        let source = try #require(frames["\(id)-source"])
        let requests = try #require(frames["\(id)-requests"])
        let tokens = try #require(frames["\(id)-tokens"])
        let requestsText = try #require(frames["\(id)-requests-text"])
        let tokensText = try #require(frames["\(id)-tokens-text"])
        #expect(row.minX >= panel.minX - 0.5)
        #expect(row.maxX <= panel.maxX + 0.5)
        #expect(requests.minX >= panel.minX - 0.5)
        #expect(tokens.maxX <= panel.maxX + 0.5)
        #expect(requestsText.minX >= requests.minX - 0.5)
        #expect(requestsText.maxX <= requests.maxX + 0.5)
        #expect(tokensText.minX >= tokens.minX - 0.5)
        #expect(tokensText.maxX <= tokens.maxX + 0.5)
        if abs(requests.midY - tokens.midY) <= 1 {
            #expect(requests.maxX <= tokens.minX + 0.5)
            #expect(requestsText.maxX <= tokensText.minX + 0.5)
        } else {
            #expect(requests.maxY <= tokens.minY + 0.5)
            #expect(requestsText.maxY <= tokensText.minY + 0.5)
        }
        #expect(name.minX >= row.minX - 0.5)
        #expect(tokens.maxX <= row.maxX + 1)
        #expect(source.maxY <= requests.minY + 1 || source.maxX <= requests.minX + 1)
        if source.maxY <= requests.minY + 1 {
            #expect(requests.minY >= source.maxY - 1)
            #expect(name.maxY <= route.minY + 0.5)
        } else {
            let leftMaxX = max(name.maxX, route.maxX, source.maxX)
            #expect(requests.minX >= leftMaxX - 1)
            #expect(source.minY >= route.maxY - 0.5)
        }
        #expect(source.minY >= name.maxY - 0.5)
    }

    private func assertLocalNarrowPage(_ frames: [String: CGRect]) throws {
        let panel = try #require(frames["dashboard-panel"])
        for id in [
            "statistics-period-day",
            "statistics-period-week",
            "statistics-period-month",
            "statistics-period-all",
        ] {
            let frame = try #require(frames[id])
            #expect(frame.minX >= panel.minX - 0.5)
            #expect(frame.maxX <= panel.maxX + 0.5)
        }
        #expect(frames["statistics-total-tokens"] != nil)
        let headerRequests = frames["header-Model-requests"]
        let headerTokens = frames["header-Model-tokens"]
        if let headerRequests, let headerTokens {
            let rowRequests = try #require(frames["long-model-0-requests"])
            let rowTokens = try #require(frames["long-model-0-tokens"])
            #expect(abs(headerRequests.maxX - rowRequests.maxX) <= 2)
            #expect(abs(headerTokens.maxX - rowTokens.maxX) <= 2)
            #expect(frames["header-Model-requests-text"] != nil)
            #expect(frames["header-Model-tokens-text"] != nil)
        } else {
            #expect(frames["section-header-Model"] != nil)
            #expect(frames["long-model-0-requests-text"] != nil)
            #expect(frames["long-model-0-tokens-text"] != nil)
        }
        try self.assertRow("long-model-0", in: frames, panel: panel)
    }

    private func assertAccountNarrowPage(_ frames: [String: CGRect]) throws {
        let panel = try #require(frames["dashboard-panel"])
        #expect(frames["local-statistics-body"] == nil)
        #expect(frames["long-model-0-row"] == nil)
        #expect(frames["account-statistics-body"] != nil)
        #expect(frames["account-report-coverage"] != nil)
        try self.assertRow("account-model-long-0", in: frames, panel: panel)
    }

    @Test
    func narrowAndLargeTextPagesReflowRowsAndPreserveSelection() throws {
        let cases: [(width: CGFloat, size: ContentSizeCategory)] = [
            (240, .large),
            (240, .accessibilityExtraExtraExtraLarge),
            (380, .accessibilityExtraExtraExtraLarge),
        ]
        for item in cases {
            var frames: [String: CGRect] = [:]
            let model = DashboardModel(snapshot: self.longSnapshot())
            let controller = self.controller(
                model: model,
                sizeCategory: item.size,
                colorScheme: .light
            ) { newFrames in frames = newFrames }
            model.openStatistics(for: .sevenDays, overviewScrollOffset: 0, invokingAnchorY: 0.5)
            self.render(controller, width: item.width, height: 900)
            try self.assertLocalNarrowPage(frames)
            #expect(model.selection.period == .sevenDays)

            self.render(controller, width: PanelLayout.preferredWidth, height: 900)
            #expect(model.selection.period == .sevenDays)
            #expect(frames["long-model-0-requests-text"] != nil)
            self.render(controller, width: item.width, height: 900)
            try self.assertLocalNarrowPage(frames)

            model.selectScope(.allDevices)
            self.render(controller, width: item.width, height: 900)
            #expect(model.selection.period == .sevenDays)
            #expect(frames["statistics-period-week"] != nil)
            try self.assertAccountNarrowPage(frames)

            model.showOverview()
            self.render(controller, width: item.width, height: 900)
            #expect(frames["statistics-page"] == nil)
            #expect(frames["tokens-title"] != nil)
        }
    }
}
