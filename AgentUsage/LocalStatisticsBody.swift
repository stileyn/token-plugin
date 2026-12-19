import SwiftUI

enum StatisticsTableMetrics {
    static let spacing = 8.0
    static let routeSpacing = 2.0
    static let requestsWidth = 66.0
    static let tokensWidth = 100.0
    static let sourceWidth = 54.0
    static let compactRequestsWidth = 44.0
    static let compactTokensWidth = 70.0
}

struct LocalStatisticsBody: View {
    let usage: PeriodUsage

    var body: some View {
        VStack(alignment: .leading, spacing: StatisticsTableMetrics.spacing) {
            switch self.usage.status {
            case .loading:
                self.stateMessage("Loading local history…")

            case .unavailable:
                self.stateMessage(self.gapMessage("Local history unavailable"))

            case .empty:
                self.stateMessage("No recorded local usage")
                self.providerSection
                Divider()
                self.modelSection
                self.definition

            case .partial:
                self.stateMessage(self.gapMessage("Partial local history"))
                self.providerSection
                Divider()
                self.modelSection
                self.definition

            case .complete:
                self.providerSection
                Divider()
                self.modelSection
                self.definition
            }
        }
        .dashboardLayoutFrame("local-statistics-body")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("local-statistics-body")
    }

    private var definition: some View {
        Text("Requests count model replies with recorded usage on this Mac.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var providerSection: some View {
        if self.usage.providers.isEmpty || self.usage.status == .empty {
            Text("No local provider usage recorded")
                .foregroundStyle(.secondary)
        } else {
            StatisticsTable(
                title: "Provider",
                rows: self.usage.providers.map { provider in
                    StatisticsRowData(
                        id: provider.id,
                        name: provider.name,
                        source: provider.source,
                        route: nil,
                        requests: provider.requests,
                        tokens: provider.tokens
                    )
                }
            )
        }
    }

    @ViewBuilder private var modelSection: some View {
        if self.usage.rows.isEmpty || self.usage.status == .empty {
            Text("No recorded model replies")
                .foregroundStyle(.secondary)
        } else {
            StatisticsTable(
                title: "Model",
                rows: self.usage.rows.map { row in
                    StatisticsRowData(
                        id: row.id,
                        name: row.name,
                        source: "Local",
                        route: row.route,
                        requests: row.requests,
                        tokens: row.tokens
                    )
                }
            )
        }
    }

    private func stateMessage(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .dashboardLayoutFrame("local-statistics-state")
    }

    private func gapMessage(_ prefix: String) -> String {
        guard !self.usage.unavailableSources.isEmpty else {
            return prefix
        }
        let sources = self.usage.unavailableSources.joined(separator: ", ")
        return "\(prefix) · Missing source: \(sources)"
    }
}
