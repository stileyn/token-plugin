import SwiftUI
import Testing

@MainActor
struct PeriodControlLayoutTests {
    private let periods = ["day", "week", "month", "all"]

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

    private func frames(
        periods: PeriodSnapshots,
        selected: UsagePeriod,
        width: CGFloat,
        sizeCategory: DynamicTypeSize
    ) -> [String: CGRect] {
        var frames: [String: CGRect] = [:]
        let view = StatisticsPeriodPicker(
            local: periods,
            account: .empty,
            scope: .thisMac,
            selectedPeriod: selected
        ) { period in
            Issue.record("Unexpected selection: \(period)")
        }
        .environment(\.dynamicTypeSize, sizeCategory)
        .onPreferenceChange(DashboardLayoutFramePreferenceKey.self) { newFrames in
            frames = newFrames
        }
        let controller = NSHostingController(rootView: AnyView(view))
        controller.view.frame = CGRect(x: 0, y: 0, width: width, height: 1_000)
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        return frames
    }

    private func overviewFrames(
        periods: PeriodSnapshots,
        width: CGFloat,
        sizeCategory: DynamicTypeSize
    ) -> [String: CGRect] {
        var frames: [String: CGRect] = [:]
        let view = OverviewPeriodsView(periods: periods) { period, _ in
            Issue.record("Unexpected selection: \(period)")
        }
        .environment(\.dynamicTypeSize, sizeCategory)
        .onPreferenceChange(DashboardLayoutFramePreferenceKey.self) { newFrames in
            frames = newFrames
        }
        let controller = NSHostingController(rootView: AnyView(view))
        controller.view.frame = CGRect(x: 0, y: 0, width: width, height: 1_000)
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        return frames
    }

    private func intrinsicWidths(
        periods: PeriodSnapshots,
        width: CGFloat,
        sizeCategory: DynamicTypeSize
    ) -> [String: CGFloat] {
        var widths: [String: CGFloat] = [:]
        let view = OverviewPeriodsView(periods: periods) { period, _ in
            Issue.record("Unexpected selection: \(period)")
        }
        .environment(\.dynamicTypeSize, sizeCategory)
        .onPreferenceChange(PeriodIntrinsicWidthPreferenceKey.self) { newWidths in
            widths = newWidths
        }
        let controller = NSHostingController(rootView: AnyView(view))
        controller.view.frame = CGRect(x: 0, y: 0, width: width, height: 1_000)
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        return widths
    }

    func assertControl(
        _ id: String,
        frames: [String: CGRect],
        prefix: String
    ) throws {
        let button = try #require(frames["\(prefix)-\(id)"])
        let label = try #require(frames["\(prefix)-\(id)-label"])
        let value = try #require(frames["\(prefix)-\(id)-value"])

        #expect(!button.isEmpty)
        #expect(!label.isEmpty)
        #expect(!value.isEmpty)
        #expect(label.maxY <= value.minY)
        #expect(abs(label.midX - button.midX) <= 1)
        #expect(abs(value.midX - button.midX) <= 1)
        #expect(label.minX > button.minX)
        #expect(label.maxX < button.maxX)
        #expect(label.minY > button.minY)
        #expect(value.minX > button.minX)
        #expect(value.maxX < button.maxX)
        #expect(value.maxY < button.maxY)
    }

    private func assertAllControls(
        selected: UsagePeriod,
        width: CGFloat,
        sizeCategory: DynamicTypeSize,
        periods: PeriodSnapshots
    ) throws {
        let frames = self.frames(
            periods: periods,
            selected: selected,
            width: width,
            sizeCategory: sizeCategory
        )
        for id in self.periods {
            try self.assertControl(id, frames: frames, prefix: "statistics-period")
        }
    }

    @Test
    func allTimeMatchesTheVerticalCenteredControlPattern() throws {
        try self.assertAllControls(
            selected: .allTime,
            width: PanelLayout.preferredWidth,
            sizeCategory: .large,
            periods: self.snapshots(tokens: 240, allTimeTokens: 1_200)
        )
    }

    @Test
    func selectionWidthsAndTextSizesPreserveClearance() throws {
        for selected in [UsagePeriod.today, .allTime] {
            for width in [PanelLayout.preferredWidth, 240] {
                for sizeCategory in [DynamicTypeSize.large, .accessibility3] {
                    try self.assertAllControls(
                        selected: selected,
                        width: width,
                        sizeCategory: sizeCategory,
                        periods: self.snapshots(tokens: 0, allTimeTokens: 4_561_234_567)
                    )
                }
            }
        }
    }

    @Test
    func firstThreeControlsShareColumnsOrReflowInOrder() throws {
        let wide = self.overviewFrames(
            periods: self.snapshots(tokens: 240, allTimeTokens: 1_200),
            width: PanelLayout.preferredWidth,
            sizeCategory: .large
        )
        let day = try #require(wide["period-day"])
        let week = try #require(wide["period-week"])
        let month = try #require(wide["period-month"])
        #expect(abs(day.width - week.width) <= 1)
        #expect(abs(week.width - month.width) <= 1)
        #expect(abs(day.midY - week.midY) <= 1)
        #expect(abs(week.midY - month.midY) <= 1)

        let narrow = self.overviewFrames(
            periods: self.snapshots(tokens: 240, allTimeTokens: 1_200),
            width: 150,
            sizeCategory: .accessibility3
        )
        let narrowDay = try #require(narrow["period-day"])
        let narrowWeek = try #require(narrow["period-week"])
        let narrowMonth = try #require(narrow["period-month"])
        let all = try #require(narrow["period-all"])
        #expect(narrowDay.maxY <= narrowWeek.minY)
        #expect(narrowWeek.maxY <= narrowMonth.minY)
        #expect(narrowMonth.maxY <= all.minY)
        #expect(all.width >= narrowDay.width)
    }

    private func unequalSnapshots() -> PeriodSnapshots {
        func usage(_ tokens: Int) -> PeriodUsage {
            PeriodUsage(requests: 1, tokens: tokens, dateRange: "Synthetic", rows: [])
        }
        return PeriodSnapshots(
            today: usage(240),
            sevenDays: usage(1_200),
            thirtyDays: usage(4_561_234_567),
            allTime: usage(0)
        )
    }

    private func equalColumnThreshold(for snapshots: PeriodSnapshots) throws -> CGFloat {
        let widths = self.intrinsicWidths(
            periods: snapshots,
            width: PanelLayout.preferredWidth,
            sizeCategory: .large
        )
        let primary = ["day", "week", "month"]
        let widest = try #require(primary.compactMap { widths[$0] }.max())
        let wide = self.overviewFrames(
            periods: snapshots,
            width: PanelLayout.preferredWidth,
            sizeCategory: .large
        )
        let day = try #require(wide["period-day"])
        let week = try #require(wide["period-week"])
        let month = try #require(wide["period-month"])
        let gaps = week.minX - day.maxX + month.minX - week.maxX
        return widest * CGFloat(primary.count) + gaps
    }

    @Test
    func equalColumnThresholdUsesTheWidestPrimaryControl() throws {
        let snapshots = self.unequalSnapshots()
        let threshold = try self.equalColumnThreshold(for: snapshots)
        let contentWidths = self.intrinsicWidths(
            periods: snapshots,
            width: PanelLayout.preferredWidth,
            sizeCategory: .large
        )
        var frames: [String: CGRect] = [:]
        let view = OverviewPeriodsView(periods: snapshots) { period, _ in
            Issue.record("Unexpected selection: \(period)")
        }
        .environment(\.dynamicTypeSize, DynamicTypeSize.large)
        .onPreferenceChange(DashboardLayoutFramePreferenceKey.self) { newFrames in
            frames = newFrames
        }
        let controller = NSHostingController(rootView: AnyView(view))
        func render(_ width: CGFloat) {
            controller.view.frame = CGRect(x: 0, y: 0, width: width, height: 1_000)
            controller.view.layoutSubtreeIfNeeded()
            controller.view.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }

        render(threshold)
        try self.assertHorizontalPrimaryRow(frames, contentWidths: contentWidths)

        render(threshold - 1)
        let day = try #require(frames["period-day"])
        let week = try #require(frames["period-week"])
        let month = try #require(frames["period-month"])
        let all = try #require(frames["period-all"])
        #expect(day.maxY <= week.minY)
        #expect(week.maxY <= month.minY)
        #expect(month.maxY <= all.minY)
        #expect(all.width >= day.width)

        render(PanelLayout.preferredWidth)
        try self.assertHorizontalPrimaryRow(frames, contentWidths: contentWidths)
    }
}
