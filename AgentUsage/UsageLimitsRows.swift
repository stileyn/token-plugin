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
            ForEach(self.provider.windows) { window in
                VStack(alignment: .leading, spacing: AccountStatisticsMetrics.meterSpacing) {
                    HStack {
                        Text(window.name)
                        Spacer()
                        Text(window.usedText)
                        Text(window.resetText)
                            .foregroundStyle(.secondary)
                    }
                    if let ratio = window.usedRatio {
                        ProgressView(value: min(max(ratio, 0), 1))
                            .progressViewStyle(.linear)
                    }
                }
                .font(.caption)
                .dashboardLayoutFrame("quota-\(self.provider.id)-\(window.id)")
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("quota-\(self.provider.id)-\(window.id)")
                .accessibilityLabel(window.accessibilityDescription)
            }
        }
    }
}
