import SwiftUI

struct UsageLimitsRows: View {
    let provider: ProviderUsage
    let updated: String?

    var body: some View {
        VStack(alignment: .leading, spacing: AccountStatisticsMetrics.rowSpacing) {
            if let updated = self.updated {
                Text("Limits updated \(updated)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("expanded-limits-updated")
                    .dashboardLayoutFrame("expanded-limits-updated")
            }
            if let status = self.provider.status {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(self.provider.windows) { window in
                self.window(window)
            }
        }
    }

    private func window(_ window: QuotaWindow) -> some View {
        VStack(alignment: .leading, spacing: AccountStatisticsMetrics.meterSpacing) {
            HStack {
                Text(window.displayName)
                Spacer()
                Text(window.usedText)
                Text(window.resetText)
                    .foregroundStyle(.secondary)
            }
            if let ratio = window.usedRatio {
                ProgressView(value: ratio)
                    .progressViewStyle(.linear)
            }
            if let detail = window.detail {
                Text(detail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.caption)
        .dashboardLayoutFrame("quota-\(self.provider.id)-\(window.id)")
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("quota-\(self.provider.id)-\(window.id)")
        .accessibilityLabel(window.accessibilityDescription)
    }
}
