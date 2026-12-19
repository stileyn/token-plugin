import SwiftUI

enum AccountStatisticsMetrics {
    static let sectionSpacing = 12.0
    static let rowSpacing = 8.0
    static let contentSpacing = 6.0
    static let meterSpacing = 3.0
}

struct AccountStatisticsBody: View {
    let usage: AccountPeriodUsage
    let providers: [ProviderUsage]
    let quotaUpdated: String?
    @State private var expanded: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: AccountStatisticsMetrics.sectionSpacing) {
            self.reportSection
            self.unlinkedLimits
            self.modelSection
            Text(
                "Only provider reports contribute. Mac history, quotas and billing cycles "
                    + "are not added to calendar totals."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .dashboardLayoutFrame("account-statistics-body")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account-statistics-body")
    }

    @ViewBuilder private var reportSection: some View {
        if self.usage.providers.isEmpty {
            Text(self.usage.status)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .dashboardLayoutFrame("account-statistics-state")
        } else {
            ForEach(self.usage.providers) { report in
                self.reportCard(report)
                Divider()
            }
        }
    }

    @ViewBuilder private var unlinkedLimits: some View {
        let linked = Set(self.usage.providers.compactMap(\.limitsProviderID))
        ForEach(self.providers.filter { $0.checksEnabled && !linked.contains($0.id) }) { provider in
            self.unlinkedCard(provider)
        }
    }

    @ViewBuilder private var modelSection: some View {
        if !self.usage.rows.isEmpty {
            StatisticsTable(
                title: "Model",
                rows: self.usage.rows.map { row in
                    StatisticsRowData(
                        id: row.id,
                        name: row.name,
                        source: "API",
                        route: row.route,
                        requests: row.requests,
                        tokens: row.tokens
                    )
                }
            )
        }
    }

    init(
        usage: AccountPeriodUsage,
        providers: [ProviderUsage],
        quotaUpdated: String?
    ) {
        self.init(
            usage: usage,
            providers: providers,
            quotaUpdated: quotaUpdated,
            initiallyExpanded: []
        )
    }

    init(
        usage: AccountPeriodUsage,
        providers: [ProviderUsage],
        quotaUpdated: String?,
        initiallyExpanded: Set<String>
    ) {
        self.usage = usage
        self.providers = providers
        self.quotaUpdated = quotaUpdated
        self._expanded = State(initialValue: initiallyExpanded)
    }

    private func unlinkedCard(_ provider: ProviderUsage) -> some View {
        VStack(alignment: .leading, spacing: AccountStatisticsMetrics.contentSpacing) {
            Text(provider.name)
                .font(.headline)
            Text(
                provider.windows.isEmpty ? (provider.status ?? "Limits unavailable") : "Limits only"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if !provider.windows.isEmpty {
                self.unlinkedDisclosure(provider)
            }
        }
        .dashboardLayoutFrame("quota-only-\(provider.id)")
    }

    private func unlinkedDisclosure(_ provider: ProviderUsage) -> some View {
        DisclosureGroup(
            "Usage limits",
            isExpanded: Binding(
                get: { self.expanded.contains(provider.id) },
                set: { isExpanded in
                    if isExpanded {
                        self.expanded.insert(provider.id)
                    } else {
                        self.expanded.remove(provider.id)
                    }
                }
            )
        ) {
            UsageLimitsRows(provider: provider, updated: self.quotaUpdated)
        }
        .accessibilityIdentifier("limits-\(provider.id)")
    }

    private func reportCard(_ report: AccountProviderReport) -> some View {
        VStack(alignment: .leading, spacing: AccountStatisticsMetrics.contentSpacing) {
            HStack {
                Text(report.name)
                    .font(.headline)
                    .dashboardLayoutFrame("account-report-\(report.id)-name")
                Spacer()
                Text(report.kind)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .dashboardLayoutFrame("account-report-\(report.id)-kind")
            }
            Text(report.summary)
                .fixedSize(horizontal: false, vertical: true)
                .dashboardLayoutFrame("account-report-\(report.id)-summary")
            Text(report.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .dashboardLayoutFrame("account-report-\(report.id)-detail")
            HStack {
                Text(report.updated)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .dashboardLayoutFrame("account-report-\(report.id)-updated")
                Spacer()
                self.limitsButton(report)
            }
            if self.expanded.contains(report.id), let provider = self.provider(for: report) {
                UsageLimitsRows(provider: provider, updated: self.quotaUpdated)
            }
        }
        .dashboardLayoutFrame("account-report-\(report.id)")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account-report-\(report.id)")
    }

    @ViewBuilder
    private func limitsButton(_ report: AccountProviderReport) -> some View {
        if let provider = self.provider(for: report), !provider.windows.isEmpty {
            Button {
                self.toggle(report.id)
            } label: {
                Label(
                    "Usage limits",
                    systemImage: self.expanded.contains(report.id)
                        ? "chevron.down" : "chevron.right"
                )
                .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("limits-\(report.id)")
            .accessibilityValue(self.expanded.contains(report.id) ? "Expanded" : "Collapsed")
            .dashboardLayoutFrame("limits-\(report.id)")
        }
    }

    private func provider(for report: AccountProviderReport) -> ProviderUsage? {
        guard let id = report.limitsProviderID else {
            return nil
        }
        return self.providers.first { $0.id == id }
    }

    private func toggle(_ id: String) {
        if self.expanded.contains(id) {
            self.expanded.remove(id)
        } else {
            self.expanded.insert(id)
        }
    }
}
