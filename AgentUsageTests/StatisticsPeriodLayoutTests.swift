import SwiftUI
import Testing

@MainActor
struct StatisticsPeriodLayoutTests {
    private let periods = ["day", "week", "month", "all"]
    private let controlLayout = PeriodControlLayoutTests()

    private func snapshots(tokens: Int, allTimeTokens: Int) -> PeriodSnapshots {
        let usage = PeriodUsage(requests: 1, tokens: tokens, dateRange: "Synthetic", rows: [])
        let allTime = PeriodUsage(
            requests: 1,
            tokens: allTimeTokens,
            dateRange: "Synthetic",
            rows: []
        )
        return PeriodSnapshots(
            today: usage,
            sevenDays: usage,
            thirtyDays: usage,
            allTime: allTime
        )
    }

    private func pickerIntrinsicWidths(
        periods: PeriodSnapshots,
        account: AccountPeriodSnapshots,
        scope: UsageStatisticsScope
    ) -> [String: CGFloat] {
        var widths: [String: CGFloat] = [:]
        let view = StatisticsPeriodPicker(
            local: periods,
            account: account,
            scope: scope,
            selectedPeriod: .today
        ) { _ in
            Issue.record("Unexpected selection")
        }
        .environment(\.dynamicTypeSize, DynamicTypeSize.large)
        .onPreferenceChange(PeriodIntrinsicWidthPreferenceKey.self) { newWidths in
            widths = newWidths
        }
        let controller = NSHostingController(rootView: AnyView(view))
        controller.view.frame = CGRect(
            x: 0,
            y: 0,
            width: PanelLayout.preferredWidth,
            height: 1_000
        )
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        return widths
    }

    private func assertHorizontalPickerRow(_ frames: [String: CGRect]) throws {
        let day = try #require(frames["statistics-period-day"])
        let week = try #require(frames["statistics-period-week"])
        let month = try #require(frames["statistics-period-month"])
        let all = try #require(frames["statistics-period-all"])
        #expect(abs(day.width - week.width) <= 1)
        #expect(abs(week.width - month.width) <= 1)
        #expect(abs(month.width - all.width) <= 1)
        #expect(abs(day.midY - week.midY) <= 1)
        #expect(abs(week.midY - month.midY) <= 1)
        #expect(abs(month.midY - all.midY) <= 1)
        #expect(day.maxX <= week.minX)
        #expect(week.maxX <= month.minX)
        #expect(month.maxX <= all.minX)
    }

    private func assertTwoColumnPickerGrid(_ frames: [String: CGRect]) throws {
        let day = try #require(frames["statistics-period-day"])
        let week = try #require(frames["statistics-period-week"])
        let month = try #require(frames["statistics-period-month"])
        let all = try #require(frames["statistics-period-all"])
        #expect(abs(day.midY - week.midY) <= 1)
        #expect(abs(month.midY - all.midY) <= 1)
        #expect(day.maxX <= week.minX)
        #expect(month.maxX <= all.minX)
        #expect(max(day.maxY, week.maxY) <= month.minY)
        #expect(abs(day.width - week.width) <= 1)
        #expect(abs(month.width - all.width) <= 1)
    }

    private func assertSingleColumnPicker(_ frames: [String: CGRect]) throws {
        let day = try #require(frames["statistics-period-day"])
        let week = try #require(frames["statistics-period-week"])
        let month = try #require(frames["statistics-period-month"])
        let all = try #require(frames["statistics-period-all"])
        #expect(day.maxY <= week.minY)
        #expect(week.maxY <= month.minY)
        #expect(month.maxY <= all.minY)
        #expect(abs(day.minX - week.minX) <= 1)
        #expect(abs(week.minX - month.minX) <= 1)
        #expect(abs(month.minX - all.minX) <= 1)
    }

    private func render(
        _ controller: NSHostingController<AnyView>,
        width: CGFloat
    ) {
        controller.view.frame = CGRect(x: 0, y: 0, width: width, height: 1_000)
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }

    private func assertControl(
        _ id: String,
        frames: [String: CGRect]
    ) throws {
        try self.controlLayout.assertControl(
            id,
            frames: frames,
            prefix: "statistics-period"
        )
    }

    private func assertScope(
        _ scope: UsageStatisticsScope,
        snapshots: PeriodSnapshots,
        account: AccountPeriodSnapshots
    ) throws {
        let widths = self.pickerIntrinsicWidths(
            periods: snapshots,
            account: account,
            scope: scope
        )
        let widest = try #require(widths.values.max())
        let gap = PeriodMetrics.rowSpacing
        let fourThreshold = widest * 4 + gap * 3
        let twoThreshold = widest * 2 + gap
        var frames: [String: CGRect] = [:]
        let view = StatisticsPeriodPicker(
            local: snapshots,
            account: account,
            scope: scope,
            selectedPeriod: .sevenDays
        ) { _ in
            Issue.record("Unexpected selection")
        }
        .environment(\.dynamicTypeSize, DynamicTypeSize.large)
        .onPreferenceChange(DashboardLayoutFramePreferenceKey.self) { newFrames in
            frames = newFrames
        }
        let controller = NSHostingController(rootView: AnyView(view))

        self.render(controller, width: fourThreshold)
        try self.assertHorizontalPickerRow(frames)
        for id in self.periods {
            try self.assertControl(id, frames: frames)
        }

        self.render(controller, width: fourThreshold - 1)
        try self.assertTwoColumnPickerGrid(frames)

        self.render(controller, width: twoThreshold - 1)
        try self.assertSingleColumnPicker(frames)
        for id in self.periods {
            try self.assertControl(id, frames: frames)
        }

        self.render(controller, width: PanelLayout.preferredWidth)
        try self.assertHorizontalPickerRow(frames)
    }

    @Test
    func statisticsPickerUsesFourTwoOrOneColumnsAtMeasuredThresholds() throws {
        let snapshots = self.snapshots(tokens: 240, allTimeTokens: 4_561_234_567)
        let account = SyntheticDashboard.snapshot.accountPeriods
        for scope in [UsageStatisticsScope.thisMac, .allDevices] {
            try self.assertScope(scope, snapshots: snapshots, account: account)
        }
    }
}
