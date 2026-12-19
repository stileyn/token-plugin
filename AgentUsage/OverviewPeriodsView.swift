import SwiftUI

enum PeriodMetrics {
    static let sectionSpacing = 12.0
    static let controlSpacing = 8.0
    static let rowSpacing = 6.0
    static let valueSpacing = 2.0
    static let verticalPadding = 7.0
    static let horizontalPadding = 8.0
    static let axisCount = 2.0
    static let cornerRadius = 6.0
    static let selectedOpacity = 0.16
    static let separatorOpacity = 0.3
    static let borderWidth = 1.0
}

#if DEBUG
    struct OpeningProbeEnvironmentKey: EnvironmentKey {
        static let defaultValue: OpeningProbe? = nil
    }
#endif

struct OverviewViewportHeightPreferenceKey: PreferenceKey {
    static let defaultValue = 0.0

    static func reduce(value: inout Double, nextValue: () -> Double) {
        value = max(value, nextValue())
    }
}

struct OverviewInvokerFramePreferenceKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(
        value: inout [String: CGRect],
        nextValue: () -> [String: CGRect]
    ) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct PeriodButton: View {
    let period: UsagePeriod
    let value: String
    let accessibilityValue: String
    let totalTokens: Int?
    let isSelected: Bool
    let reportsOpeningTarget: Bool
    let identifierPrefix: String
    let onSelect: () -> Void

    #if DEBUG
        @Environment(\.openingProbe)
        private var openingProbe
        @ObservedObject private var readiness = PeriodControlReadiness.shared

        private var activeOpeningProbe: OpeningProbe {
            self.openingProbe ?? OpeningProbe.shared
        }
    #endif

    private var isControlDisabled: Bool {
        #if DEBUG
            self.reportsOpeningTarget
                && (self.readiness.isPermanentlyDisabled
                    || !self.readiness.isReady(for: self.period))
        #else
            false
        #endif
    }

    var body: some View {
        Button(action: self.onSelect) {
            self.labelContent
                .periodIntrinsicWidth(
                    self.period.rawValue,
                    horizontalInsets: PeriodMetrics.axisCount * PeriodMetrics.horizontalPadding
                )
                .frame(maxWidth: .infinity)
                .padding(.horizontal, PeriodMetrics.horizontalPadding)
                .padding(.vertical, PeriodMetrics.verticalPadding)
                .contentShape(Rectangle())
                .background(
                    self.isSelected
                        ? Color.accentColor.opacity(PeriodMetrics.selectedOpacity) : Color.clear
                )
                .clipShape(RoundedRectangle(cornerRadius: PeriodMetrics.cornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: PeriodMetrics.cornerRadius)
                        .stroke(
                            self.isSelected
                                ? Color.accentColor
                                : Color.secondary.opacity(PeriodMetrics.separatorOpacity),
                            lineWidth: PeriodMetrics.borderWidth
                        )
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(self.period.title), \(self.accessibilityValue)")
        .accessibilityAddTraits(self.isSelected ? .isSelected : [])
        .accessibilityHint(
            self.reportsOpeningTarget ? "Opens usage statistics" : "Changes the selected period"
        )
        .accessibilityIdentifier("\(self.identifierPrefix)-\(self.period.rawValue)")
        .dashboardLayoutFrame("\(self.identifierPrefix)-\(self.period.rawValue)")
        .dashboardMinimumControlHeight()
        .disabled(self.isControlDisabled)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .preference(
                        key: OverviewInvokerFramePreferenceKey.self,
                        value: self.reportsOpeningTarget
                            ? [self.period.rawValue: proxy.frame(in: .named("overview-scroll"))]
                            : [:]
                    )
            }
        )
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { self.report(proxy) }
                    .onChange(of: proxy.frame(in: .global)) { self.report(proxy) }
                    .onChange(of: self.isControlDisabled) { self.report(proxy) }
                    .onDisappear { self.reportRemoval() }
            }
        )
    }

    private var labelContent: some View {
        VStack(spacing: PeriodMetrics.valueSpacing) {
            Text(self.period.title)
                .font(.caption)
                .fixedSize(horizontal: true, vertical: true)
                .dashboardLayoutFrame("\(self.identifierPrefix)-\(self.period.rawValue)-label")
            Text(self.value)
                .font(.title3)
                .fontWeight(.semibold)
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: true)
                .accessibilityIdentifier(
                    "\(self.identifierPrefix)-\(self.period.rawValue)-value"
                )
                .dashboardLayoutFrame("\(self.identifierPrefix)-\(self.period.rawValue)-value")
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { self.reportValue(proxy) }
                            .onChange(of: proxy.frame(in: .global)) { self.reportValue(proxy) }
                            .onChange(of: self.value) { self.reportValue(proxy) }
                            .onChange(of: self.totalTokens) { self.reportValue(proxy) }
                            .onDisappear { self.reportValueRemoval() }
                    }
                )
        }
    }

    private func report(_ proxy: GeometryProxy) {
        #if DEBUG
            guard self.reportsOpeningTarget else {
                return
            }
            let frame = proxy.frame(in: .global)
            self.activeOpeningProbe.controlPresented(
                period: self.period,
                frame: frame,
                isReady: !self.isControlDisabled,
                isPermanentlyDisabled: self.readiness.isPermanentlyDisabled
            )
        #endif
    }

    private func reportValue(_ proxy: GeometryProxy) {
        #if DEBUG
            guard self.reportsOpeningTarget, self.period == .today else {
                return
            }
            guard let totalTokens = self.totalTokens else {
                self.activeOpeningProbe.overviewValueRemoved(period: self.period)
                return
            }
            self.activeOpeningProbe.overviewValuePresented(
                period: self.period,
                totalTokens: totalTokens,
                displayedText: self.value,
                valueFrame: proxy.frame(in: .global)
            )
        #endif
    }

    private func reportRemoval() {
        #if DEBUG
            guard self.reportsOpeningTarget else {
                return
            }
            self.activeOpeningProbe.controlRemoved(period: self.period)
        #endif
    }

    private func reportValueRemoval() {
        #if DEBUG
            guard self.reportsOpeningTarget else {
                return
            }
            self.activeOpeningProbe.overviewValueRemoved(period: self.period)
        #endif
    }
}

struct OverviewPeriodsView: View {
    let periods: PeriodSnapshots
    let invokingPeriod: UsagePeriod?
    let restorationToken: Int
    let onOpen: (UsagePeriod, CGRect?) -> Void
    @State private var intrinsicWidths: [String: CGFloat] = [:]
    @State private var controlFrames: [String: CGRect] = [:]
    @FocusState private var focusedPeriod: UsagePeriod?
    private let primaryPeriods: [UsagePeriod] = [.today, .sevenDays, .thirtyDays]

    private var primaryMinimumWidth: CGFloat {
        let widest =
            self.primaryPeriods
            .map { period in self.intrinsicWidths[period.rawValue] ?? 0 }
            .max() ?? 0
        return widest * CGFloat(self.primaryPeriods.count)
            + CGFloat(self.primaryPeriods.count - 1) * PeriodMetrics.rowSpacing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PeriodMetrics.sectionSpacing) {
            HStack {
                Text("Tokens")
                    .font(.headline)
                    .dashboardLayoutFrame("tokens-title")
                Spacer()
                Text("This Mac")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: PeriodMetrics.controlSpacing) {
                AdaptivePeriodRowLayout(
                    columnCount: self.primaryPeriods.count,
                    minimumRowWidth: self.primaryMinimumWidth,
                    columnSpacing: PeriodMetrics.rowSpacing,
                    rowSpacing: PeriodMetrics.controlSpacing
                ) {
                    ForEach(self.primaryPeriods) { period in
                        self.button(for: period)
                    }
                }
                self.button(for: .allTime)
            }
            Text(self.periods.overviewStatusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .dashboardLayoutFrame("overview-detail-hint")
        }
        .task(id: self.restorationToken) {
            self.restoreFocus()
        }
        .onPreferenceChange(PeriodIntrinsicWidthPreferenceKey.self) { widths in
            self.intrinsicWidths = widths
        }
        .onPreferenceChange(OverviewInvokerFramePreferenceKey.self) { frames in
            self.controlFrames = frames
        }
    }

    init(
        periods: PeriodSnapshots,
        onOpen: @escaping (UsagePeriod, CGRect?) -> Void
    ) {
        self.init(
            periods: periods,
            invokingPeriod: nil,
            restorationToken: 0,
            onOpen: onOpen
        )
    }

    init(
        periods: PeriodSnapshots,
        invokingPeriod: UsagePeriod?,
        restorationToken: Int,
        onOpen: @escaping (UsagePeriod, CGRect?) -> Void
    ) {
        self.periods = periods
        self.invokingPeriod = invokingPeriod
        self.restorationToken = restorationToken
        self.onOpen = onOpen
    }

    private func restoreFocus() {
        guard self.restorationToken > 0, let period = self.invokingPeriod else {
            return
        }
        self.focusedPeriod = period
    }

    private func button(for period: UsagePeriod) -> some View {
        let usage = self.periods.snapshot(for: period)
        return PeriodButton(
            period: period,
            value: usage.displayedTokens,
            accessibilityValue: usage.overviewAccessibilityValue,
            totalTokens: usage.tokensAvailable ? usage.tokens : nil,
            isSelected: false,
            reportsOpeningTarget: true,
            identifierPrefix: "period"
        ) {
            self.onOpen(period, self.controlFrames[period.rawValue])
        }
        .focused(self.$focusedPeriod, equals: period)
        .id("overview-period-\(period.rawValue)")
    }
}

#if DEBUG
    extension EnvironmentValues {
        var openingProbe: OpeningProbe? {
            get { self[OpeningProbeEnvironmentKey.self] }
            set { self[OpeningProbeEnvironmentKey.self] = newValue }
        }
    }
#endif
