import SwiftUI

private enum StatisticsPeriodPickerMetrics {
    static let fourColumns = 4
    static let twoColumns = 2
    static let oneColumn = 1
    static let columnOptions = [fourColumns, twoColumns, oneColumn]
}

struct StatisticsPeriodPicker: View {
    let local: PeriodSnapshots
    let account: AccountPeriodSnapshots
    let scope: UsageStatisticsScope
    let selectedPeriod: UsagePeriod
    let onSelect: (UsagePeriod) -> Void
    @State private var intrinsicWidths: [String: CGFloat] = [:]
    @FocusState private var focusedPeriod: UsagePeriod?
    private let columnOptions = StatisticsPeriodPickerMetrics.columnOptions

    private var widest: CGFloat {
        UsagePeriod.allCases
            .map { period in self.intrinsicWidths[period.rawValue] ?? 0 }
            .max() ?? 0
    }

    var body: some View {
        AdaptivePeriodGridLayout(
            minimumColumnWidth: self.widest,
            columnOptions: self.columnOptions,
            columnSpacing: PeriodMetrics.rowSpacing,
            rowSpacing: PeriodMetrics.controlSpacing
        ) {
            ForEach(UsagePeriod.allCases) { period in
                self.button(for: period)
            }
        }
        .onPreferenceChange(PeriodIntrinsicWidthPreferenceKey.self) { widths in
            self.intrinsicWidths = widths
        }
    }

    private func button(for period: UsagePeriod) -> some View {
        let localUsage = self.local.snapshot(for: period)
        let accountUsage = self.account.snapshot(for: period)
        let value: String
        let accessibilityValue: String
        if self.scope == .thisMac {
            value = localUsage.displayedTokens
            accessibilityValue = localUsage.overviewAccessibilityValue
        } else if let tokens = accountUsage.confirmedTokens {
            let compact = TokenFormatter.compact(tokens)
            value = accountUsage.isLowerBound ? "≥\(compact)" : compact
            accessibilityValue =
                accountUsage.isLowerBound
                ? "At least \(TokenFormatter.exact(tokens)) confirmed tokens"
                : "\(TokenFormatter.exact(tokens)) confirmed tokens"
        } else {
            value = "—"
            accessibilityValue = "Token report unavailable"
        }
        return PeriodButton(
            period: period,
            value: value,
            accessibilityValue: accessibilityValue,
            totalTokens: nil,
            isSelected: self.selectedPeriod == period,
            reportsOpeningTarget: false,
            identifierPrefix: "statistics-period"
        ) {
            self.onSelect(period)
        }
        .focused(self.$focusedPeriod, equals: period)
    }
}
