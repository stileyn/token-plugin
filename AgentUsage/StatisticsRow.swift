import SwiftUI

struct StatisticsRowData: Identifiable, Equatable {
    let id: String
    let name: String
    let source: String
    let route: String?
    let requests: Int?
    let tokens: Int
}

enum StatisticsRowLayoutMode {
    case full
    case compact
    case stacked
    case labelled
}

enum StatisticsNumericColumn {
    case requests
    case tokens
}

struct StatisticsColumnWidthPreferenceKey: PreferenceKey {
    static let defaultValue: [StatisticsNumericColumn: CGFloat] = [:]

    static func reduce(
        value: inout [StatisticsNumericColumn: CGFloat],
        nextValue: () -> [StatisticsNumericColumn: CGFloat]
    ) {
        value.merge(nextValue()) { current, new in max(current, new) }
    }
}

struct StatisticsTable: View {
    let title: String
    let rows: [StatisticsRowData]
    @ScaledMetric(relativeTo: .body)
    private var sourceWidth = StatisticsTableMetrics.sourceWidth
    @ScaledMetric(relativeTo: .body)
    private var fullRequestsWidth = StatisticsTableMetrics.requestsWidth
    @ScaledMetric(relativeTo: .body)
    private var fullTokensWidth = StatisticsTableMetrics.tokensWidth
    @ScaledMetric(relativeTo: .body)
    private var compactRequestsWidth = StatisticsTableMetrics.compactRequestsWidth
    @ScaledMetric(relativeTo: .body)
    private var compactTokensWidth = StatisticsTableMetrics.compactTokensWidth
    @State private var measuredWidths: [StatisticsNumericColumn: CGFloat] = [:]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            self.section(mode: .full)
            self.section(mode: .compact)
            self.section(mode: .stacked)
            self.section(mode: .labelled)
        }
        .onPreferenceChange(StatisticsColumnWidthPreferenceKey.self) { widths in
            self.updateMeasuredWidths(widths)
        }
    }

    private var fullRequestsColumnWidth: CGFloat {
        max(self.fullRequestsWidth, self.measuredWidths[.requests] ?? 0)
    }

    private var fullTokensColumnWidth: CGFloat {
        max(self.fullTokensWidth, self.measuredWidths[.tokens] ?? 0)
    }

    private var compactRequestsColumnWidth: CGFloat {
        max(self.compactRequestsWidth, self.measuredWidths[.requests] ?? 0)
    }

    private var compactTokensColumnWidth: CGFloat {
        max(self.compactTokensWidth, self.measuredWidths[.tokens] ?? 0)
    }

    private func section(mode: StatisticsRowLayoutMode) -> some View {
        let widths = self.widths(for: mode)
        return VStack(alignment: .leading, spacing: StatisticsTableMetrics.spacing) {
            StatisticsSectionHeader(
                title: self.title,
                mode: mode,
                sourceWidth: self.sourceWidth,
                requestsWidth: widths.requests,
                tokensWidth: widths.tokens
            )
            ForEach(self.rows) { row in
                StatisticsRow(
                    data: row,
                    mode: mode,
                    sourceWidth: self.sourceWidth,
                    requestsWidth: widths.requests,
                    tokensWidth: widths.tokens
                )
            }
        }
    }

    private func widths(
        for mode: StatisticsRowLayoutMode
    ) -> (requests: CGFloat, tokens: CGFloat) {
        switch mode {
        case .full:
            return (self.fullRequestsColumnWidth, self.fullTokensColumnWidth)

        case .compact, .stacked, .labelled:
            return (self.compactRequestsColumnWidth, self.compactTokensColumnWidth)
        }
    }

    private func updateMeasuredWidths(
        _ widths: [StatisticsNumericColumn: CGFloat]
    ) {
        var updated = self.measuredWidths
        for (column, width) in widths {
            updated[column] = max(updated[column] ?? 0, width)
        }
        if updated != self.measuredWidths {
            self.measuredWidths = updated
        }
    }
}

struct StatisticsSectionHeader: View {
    let title: String
    let mode: StatisticsRowLayoutMode
    let sourceWidth: CGFloat
    let requestsWidth: CGFloat
    let tokensWidth: CGFloat

    var body: some View {
        self.headerContent
            .font(.caption)
            .foregroundStyle(.secondary)
            .dashboardLayoutFrame("section-header-\(self.title)")
    }

    @ViewBuilder private var headerContent: some View {
        switch self.mode {
        case .full:
            HStack {
                Text(self.title)
                Spacer()
                Text("Source")
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(width: self.sourceWidth, alignment: .leading)
                    .dashboardLayoutFrame("header-\(self.title)-source")
                self.numbers
            }

        case .compact:
            HStack {
                Text(self.title)
                Spacer()
                self.numbers
            }

        case .stacked:
            VStack(alignment: .leading, spacing: StatisticsTableMetrics.routeSpacing) {
                Text(self.title)
                HStack(spacing: StatisticsTableMetrics.spacing) {
                    Spacer(minLength: 0)
                    self.numbers
                }
            }

        case .labelled:
            Text(self.title)
        }
    }

    private var numbers: some View {
        HStack(spacing: StatisticsTableMetrics.spacing) {
            Text("Requests")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .statisticsMeasuredWidth(.requests)
                .dashboardLayoutFrame("header-\(self.title)-requests-text")
                .frame(width: self.requestsWidth, alignment: .trailing)
                .dashboardLayoutFrame("header-\(self.title)-requests")
            Text("Tokens")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .statisticsMeasuredWidth(.tokens)
                .dashboardLayoutFrame("header-\(self.title)-tokens-text")
                .frame(width: self.tokensWidth, alignment: .trailing)
                .dashboardLayoutFrame("header-\(self.title)-tokens")
        }
    }
}

struct StatisticsRow: View {
    let data: StatisticsRowData
    let mode: StatisticsRowLayoutMode
    let sourceWidth: CGFloat
    let requestsWidth: CGFloat
    let tokensWidth: CGFloat

    var body: some View {
        self.rowContent
            .monospacedDigit()
            .dashboardMinimumControlHeight()
            .dashboardLayoutFrame("\(self.data.id)-row")
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier(self.data.id)
            .accessibilityLabel(
                [
                    self.data.name,
                    self.data.route ?? self.data.source,
                    self.requestDescription,
                    "\(TokenFormatter.exact(self.data.tokens)) tokens",
                ].joined(separator: ", ")
            )
    }

    @ViewBuilder private var rowContent: some View {
        switch self.mode {
        case .full:
            HStack(alignment: .top, spacing: StatisticsTableMetrics.spacing) {
                self.fullNameAndRoute
                Spacer(minLength: 0)
                self.sourceText
                    .frame(width: self.sourceWidth, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                self.numbers
            }

        case .compact:
            HStack(alignment: .top, spacing: StatisticsTableMetrics.spacing) {
                VStack(alignment: .leading, spacing: StatisticsTableMetrics.routeSpacing) {
                    self.nameAndRoute
                    self.sourceText
                }
                Spacer(minLength: 0)
                self.numbers
            }

        case .stacked:
            VStack(alignment: .leading, spacing: StatisticsTableMetrics.routeSpacing) {
                self.nameAndRoute
                self.sourceText
                HStack(spacing: StatisticsTableMetrics.spacing) {
                    Spacer(minLength: 0)
                    self.numbers
                }
            }

        case .labelled:
            VStack(alignment: .leading, spacing: StatisticsTableMetrics.routeSpacing) {
                self.nameAndRoute
                self.sourceText
                self.labelledNumbers
            }
        }
    }

    private var fullNameAndRoute: some View {
        self.nameAndRoute
            .fixedSize(horizontal: true, vertical: false)
    }

    private var nameAndRoute: some View {
        VStack(alignment: .leading, spacing: StatisticsTableMetrics.routeSpacing) {
            Text(self.data.name)
                .fixedSize(horizontal: false, vertical: true)
                .dashboardLayoutFrame("\(self.data.id)-name")
            if let route = self.data.route {
                Text(route)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .dashboardLayoutFrame("\(self.data.id)-route")
            }
        }
    }

    private var sourceText: some View {
        Text(self.data.source)
            .font(.caption)
            .foregroundStyle(.secondary)
            .dashboardLayoutFrame("\(self.data.id)-source")
    }

    private var numbers: some View {
        HStack(spacing: StatisticsTableMetrics.spacing) {
            Text(self.data.requests.map(TokenFormatter.exact) ?? "—")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .statisticsMeasuredWidth(.requests)
                .dashboardLayoutFrame("\(self.data.id)-requests-text")
                .frame(width: self.requestsWidth, alignment: .trailing)
                .dashboardLayoutFrame("\(self.data.id)-requests")
            Text(TokenFormatter.compact(self.data.tokens))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .statisticsMeasuredWidth(.tokens)
                .accessibilityLabel("\(TokenFormatter.exact(self.data.tokens)) tokens")
                .dashboardLayoutFrame("\(self.data.id)-tokens-text")
                .frame(width: self.tokensWidth, alignment: .trailing)
                .dashboardLayoutFrame("\(self.data.id)-tokens")
        }
    }

    private var labelledNumbers: some View {
        VStack(alignment: .leading, spacing: StatisticsTableMetrics.routeSpacing) {
            Text("Requests")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(self.data.requests.map(TokenFormatter.exact) ?? "—")
                .fixedSize(horizontal: true, vertical: false)
                .statisticsMeasuredWidth(.requests)
                .dashboardLayoutFrame("\(self.data.id)-requests-text")
                .frame(maxWidth: .infinity, alignment: .trailing)
                .dashboardLayoutFrame("\(self.data.id)-requests")
            Text("Tokens")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(TokenFormatter.compact(self.data.tokens))
                .fixedSize(horizontal: true, vertical: false)
                .statisticsMeasuredWidth(.tokens)
                .accessibilityLabel("\(TokenFormatter.exact(self.data.tokens)) tokens")
                .dashboardLayoutFrame("\(self.data.id)-tokens-text")
                .frame(maxWidth: .infinity, alignment: .trailing)
                .dashboardLayoutFrame("\(self.data.id)-tokens")
        }
    }

    private var requestDescription: String {
        self.data.requests.map { request in "\(TokenFormatter.exact(request)) requests" }
            ?? "Request count unavailable"
    }
}

extension View {
    func statisticsMeasuredWidth(_ column: StatisticsNumericColumn) -> some View {
        self.background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: StatisticsColumnWidthPreferenceKey.self,
                    value: [column: proxy.size.width]
                )
            }
        )
    }
}
