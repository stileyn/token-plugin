import SwiftUI

private enum AccountLimitMetrics {
    static let usedWidth = 44.0
    static let resetWidth = 66.0
    static let windowWidth = 78.0
    static let sectionSpacing = 10.0
    static let providerSpacing = 12.0
    static let rowSpacing = 6.0
    static let meterSpacing = 8.0
    static let compactSpacing = 4.0
    static let meterHeight = 4.0
    static let trackOpacity = 0.25
}

private struct MeterTrack: View {
    let ratio: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(AccountLimitMetrics.trackOpacity))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: geometry.size.width * self.ratio, alignment: .leading)
            }
        }
        .frame(height: AccountLimitMetrics.meterHeight)
        .frame(maxWidth: .infinity)
    }
}

private struct QuotaWindowRow: View {
    let providerID: String
    let window: QuotaWindow

    var body: some View {
        VStack(alignment: .leading, spacing: AccountLimitMetrics.compactSpacing) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AccountLimitMetrics.meterSpacing) {
                    Text(self.window.displayName)
                        .frame(width: AccountLimitMetrics.windowWidth, alignment: .leading)
                    self.meter
                    Text(self.window.usedText)
                        .frame(width: AccountLimitMetrics.usedWidth, alignment: .trailing)
                    Text(self.window.resetText)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: AccountLimitMetrics.resetWidth, alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: AccountLimitMetrics.compactSpacing) {
                    HStack {
                        Text(self.window.displayName)
                        Spacer()
                        Text(self.window.usedText)
                    }
                    self.meter
                    Text(self.window.resetText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let detail = self.window.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .monospacedDigit()
        .dashboardLayoutFrame("quota-\(self.providerID)-\(self.window.id)")
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("quota-\(self.providerID)-\(self.window.id)")
        .accessibilityLabel(self.window.accessibilityDescription)
    }

    private var meter: some View {
        Group {
            if let ratio = self.window.usedRatio {
                MeterTrack(ratio: ratio)
            } else {
                Text("No meter")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ProviderUsageView: View {
    let provider: ProviderUsage

    var body: some View {
        VStack(alignment: .leading, spacing: AccountLimitMetrics.rowSpacing) {
            HStack(alignment: .firstTextBaseline) {
                Text(self.provider.name)
                    .font(.headline)
                if let plan = self.provider.plan {
                    Text(plan)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let status = self.provider.status {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quota-provider-status-\(self.provider.id)")
            }

            VStack(spacing: AccountLimitMetrics.rowSpacing) {
                ForEach(self.provider.windows) { window in
                    QuotaWindowRow(providerID: self.provider.id, window: window)
                }
            }
        }
    }
}

struct AccountLimitsView: View {
    let providers: [ProviderUsage]
    let updated: String?

    var body: some View {
        VStack(alignment: .leading, spacing: AccountLimitMetrics.sectionSpacing) {
            HStack {
                Text(self.updated.map { "Account limits · Updated \($0)" } ?? "Account limits")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .dashboardLayoutFrame("overview-limits-updated")
                Spacer()
                Text("Used")
                    .frame(width: AccountLimitMetrics.usedWidth, alignment: .trailing)
                Text("Resets in")
                    .frame(width: AccountLimitMetrics.resetWidth, alignment: .trailing)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if self.providers.isEmpty {
                Text("No account connections")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: AccountLimitMetrics.providerSpacing) {
                    ForEach(self.providers) { provider in
                        ProviderUsageView(provider: provider)
                    }
                }
            }
        }
    }
}
