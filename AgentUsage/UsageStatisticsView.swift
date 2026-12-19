import SwiftUI

private enum UsageStatisticsMetrics {
    static let horizontalPadding = 16.0
    static let verticalPadding = 12.0
    static let spacing = 10.0
    static let summarySpacing = 5.0
    static let scrollResetDuration = 0.15
}

private enum StatisticsFocus: Hashable {
    case back
}

enum StatisticsShortcut: Equatable {
    case back
    case selectScope(UsageStatisticsScope)
    case selectPeriod(UsagePeriod)
    case movePeriod(Int)
    case refresh

    static func resolve(
        key: KeyEquivalent,
        hasModifiers: Bool
    ) -> Self? {
        guard !hasModifiers else {
            return nil
        }
        if let scope = Self.scope(for: key) {
            return .selectScope(scope)
        }
        if let period = Self.period(for: key) {
            return .selectPeriod(period)
        }
        return Self.command(for: key)
    }

    private static func scope(for key: KeyEquivalent) -> UsageStatisticsScope? {
        switch key {
        case "l":
            return .thisMac

        case "g":
            return .allDevices

        default:
            return nil
        }
    }

    private static func period(for key: KeyEquivalent) -> UsagePeriod? {
        switch key {
        case "1":
            return .today

        case "2":
            return .sevenDays

        case "3":
            return .thirtyDays

        case "4":
            return .allTime

        default:
            return nil
        }
    }

    private static func command(for key: KeyEquivalent) -> Self? {
        switch key {
        case .delete:
            return .back

        case .leftArrow:
            return .movePeriod(-1)

        case .rightArrow:
            return .movePeriod(1)

        case "r":
            return .refresh

        default:
            return nil
        }
    }

    static func moved(from period: UsagePeriod, by offset: Int) -> UsagePeriod {
        guard let index = UsagePeriod.allCases.firstIndex(of: period) else {
            return period
        }
        let count = UsagePeriod.allCases.count
        let next = (index + offset + count) % count
        return UsagePeriod.allCases[next]
    }
}

struct UsageStatisticsView: View {
    let snapshot: DashboardSnapshot
    let selection: DashboardSelection
    let onBack: () -> Void
    let onClose: () -> Void
    let onScope: @MainActor (UsageStatisticsScope) -> Void
    let onPeriod: (UsagePeriod) -> Void
    let onRefresh: () -> Void
    @State private var minimumBodyHeight = DashboardViewportMetrics.initialMinimumHeight
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @FocusState private var focusedControl: StatisticsFocus?

    var body: some View {
        ViewThatFits(in: .vertical) {
            self.inlineContent
            self.detailScrollingLayout
            self.wholePageLayout
        }
        .dashboardLayoutFrame("statistics-page")
        .onPreferenceChange(
            ControlHeightPreferenceKey.self,
            perform: self.updateMinimumBodyHeight
        )
        .onKeyPress(phases: .down) { press in
            self.handleKey(press)
        }
        .task {
            self.focusedControl = .back
        }
    }

    private var detailScrollingLayout: some View {
        FlexibleRegionLayout(
            flexibleIndex: 1,
            minimumFlexibleHeight: self.minimumBodyHeight
        ) {
            VStack(spacing: 0) {
                self.chrome
                Divider()
            }
            ScrollViewReader { proxy in
                ScrollView {
                    self.paddedDetails.id("statistics-detail-top")
                }
                .dashboardLayoutFrame("statistics-detail-viewport")
                .onChange(of: self.selection.detailResetToken) {
                    self.resetDetail(using: proxy, anchor: "statistics-detail-top")
                }
            }
        }
    }

    private var wholePageLayout: some View {
        ScrollViewReader { proxy in
            ScrollView {
                self.inlineContent.id("statistics-page-top")
            }
            .dashboardLayoutFrame("statistics-whole-page")
            .onChange(of: self.selection.detailResetToken) {
                self.resetDetail(using: proxy, anchor: "statistics-page-top")
            }
        }
    }

    private var inlineContent: some View {
        VStack(spacing: 0) {
            self.chrome
            Divider()
            self.paddedDetails
        }
    }

    private var paddedDetails: some View {
        self.details
            .padding(.horizontal, UsageStatisticsMetrics.horizontalPadding)
            .padding(.vertical, UsageStatisticsMetrics.verticalPadding)
            .dashboardLayoutFrame("statistics-details")
    }

    private var chrome: some View {
        VStack(alignment: .leading, spacing: UsageStatisticsMetrics.spacing) {
            self.navigationHeader
            self.scopeSelector
            StatisticsPeriodPicker(
                local: self.snapshot.periods,
                account: self.snapshot.accountPeriods,
                scope: self.selection.scope,
                selectedPeriod: self.selection.period,
                onSelect: self.onPeriod
            )
            self.summary
            HStack {
                Spacer()
                Button("Refresh", action: self.onRefresh)
                    .accessibilityIdentifier("statistics-refresh")
            }
        }
        .padding(.horizontal, UsageStatisticsMetrics.horizontalPadding)
        .padding(.vertical, UsageStatisticsMetrics.verticalPadding)
        .dashboardLayoutFrame("statistics-chrome")
    }

    private var navigationHeader: some View {
        HStack {
            Button {
                self.onBack()
            } label: {
                Label("Back", systemImage: "chevron.backward")
            }
            .accessibilityIdentifier("statistics-back")
            .dashboardLayoutFrame("statistics-back")
            .focused(self.$focusedControl, equals: .back)
            Spacer()
            Text("Usage statistics")
                .font(.headline)
                .accessibilityIdentifier("statistics-title")
                .dashboardLayoutFrame("statistics-title")
            Spacer()
            Button("Close", action: self.onClose)
                .accessibilityIdentifier("statistics-close")
                .dashboardLayoutFrame("statistics-close")
        }
    }

    private var scopeSelector: some View {
        Picker(
            "Usage scope",
            selection: Binding(
                get: { self.selection.scope },
                set: self.onScope
            )
        ) {
            ForEach(UsageStatisticsScope.allCases) { scope in
                Text(scope.title).tag(scope)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("statistics-scope")
        .dashboardLayoutFrame("statistics-scope")
    }

    @ViewBuilder private var summary: some View {
        if self.selection.scope == .thisMac {
            self.localSummary(
                self.snapshot.periods.snapshot(for: self.selection.period)
            )
        } else {
            self.accountSummary(
                self.snapshot.accountPeriods.snapshot(for: self.selection.period)
            )
        }
    }

    @ViewBuilder private var details: some View {
        if self.selection.scope == .thisMac {
            LocalStatisticsBody(
                usage: self.snapshot.periods.snapshot(for: self.selection.period)
            )
        } else {
            AccountStatisticsBody(
                usage: self.snapshot.accountPeriods.snapshot(for: self.selection.period),
                providers: self.snapshot.providers,
                quotaUpdated: self.snapshot.accountUpdated
            )
        }
    }

    private func localSummary(_ usage: PeriodUsage) -> some View {
        VStack(alignment: .leading, spacing: UsageStatisticsMetrics.summarySpacing) {
            Text("\(usage.presentedDateRange) · Local time")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("period-range")
                .dashboardLayoutFrame("period-range")
            Text(usage.summaryTokensText)
                .font(.title3)
                .fontWeight(.semibold)
                .accessibilityIdentifier("statistics-total-tokens")
                .dashboardLayoutFrame("statistics-total-tokens")
            Text(usage.displayedRequests)
                .accessibilityIdentifier("statistics-total-requests")
                .dashboardLayoutFrame("statistics-total-requests")
            Text(usage.localStatusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .dashboardLayoutFrame("local-statistics-status")
        }
    }

    private func accountSummary(_ usage: AccountPeriodUsage) -> some View {
        VStack(alignment: .leading, spacing: UsageStatisticsMetrics.summarySpacing) {
            Text("\(usage.dateRange) · UTC")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("period-range")
                .dashboardLayoutFrame("period-range")
            self.accountTokens(usage)
            Text("Reports from \(usage.reportsReceived) of \(usage.reportsEligible)")
                .accessibilityIdentifier("account-report-coverage")
                .dashboardLayoutFrame("account-report-coverage")
            self.accountRequests(usage)
            Text(usage.status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .dashboardLayoutFrame("account-statistics-status")
        }
    }

    private func accountTokens(_ usage: AccountPeriodUsage) -> some View {
        Text(usage.displayedConfirmedTokens)
            .font(.title3)
            .fontWeight(usage.confirmedTokens == nil ? .regular : .semibold)
            .accessibilityIdentifier("statistics-total-tokens")
            .dashboardLayoutFrame("statistics-total-tokens")
    }

    private func accountRequests(_ usage: AccountPeriodUsage) -> some View {
        Text(usage.displayedReportedRequests)
            .accessibilityIdentifier("statistics-total-requests")
            .dashboardLayoutFrame("statistics-total-requests")
    }

    private func resetDetail(using proxy: ScrollViewProxy, anchor: String) {
        if self.reduceMotion {
            proxy.scrollTo(anchor, anchor: .top)
        } else {
            withAnimation(.easeOut(duration: UsageStatisticsMetrics.scrollResetDuration)) {
                proxy.scrollTo(anchor, anchor: .top)
            }
        }
    }

    private func updateMinimumBodyHeight(_ height: CGFloat) {
        self.minimumBodyHeight = height
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard
            let shortcut = StatisticsShortcut.resolve(
                key: press.key,
                hasModifiers: !press.modifiers.isEmpty
            )
        else {
            return .ignored
        }
        switch shortcut {
        case .back:
            self.onBack()

        case .movePeriod(let offset):
            let next = StatisticsShortcut.moved(
                from: self.selection.period,
                by: offset
            )
            self.onPeriod(next)

        case .selectScope(let scope):
            self.onScope(scope)

        case .selectPeriod(let period):
            self.onPeriod(period)

        case .refresh:
            self.onRefresh()
        }
        return .handled
    }
}
