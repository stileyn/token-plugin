import SwiftUI

struct QuotaSubscriptionSettingsView: View {
    private enum Metrics {
        static let spacing = 6.0
    }

    @ObservedObject var quota: QuotaCoordinator
    @FocusState private var focusedEntry: String?

    var body: some View {
        let entries = self.quota.subscriptionSettingsEntries
        return VStack(alignment: .leading, spacing: Metrics.spacing) {
            Text("Subscriptions")
                .font(.headline)
            Text(
                "Hidden subscriptions pause quota checks and usage reports. "
                    + "Local history remains visible."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if let issue = self.quota.subscriptionLayoutIssue {
                Text(issue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("subscription-layout-issue")
            }
            if entries.isEmpty {
                Text("No subscriptions configured")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(entries) { entry in
                    self.entry(entry)
                }
            }
        }
        .dashboardLayoutFrame("subscription-settings")
    }

    private func entry(_ entry: QuotaSubscriptionSettingsEntry) -> some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.name)
                    .font(.headline)
                Spacer()
                Text(entry.localLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(self.status(entry))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if entry.isHidden {
                Button("Show in panel") {
                    self.show(entry)
                }
                .accessibilityIdentifier("quota-show-subscription-\(entry.id)")
                .dashboardLayoutFrame("quota-show-subscription-\(entry.id)")
            }
        }
        .focusable()
        .focused(self.$focusedEntry, equals: entry.id)
        .dashboardLayoutFrame("subscription-setting-\(entry.id)")
    }

    private func show(_ entry: QuotaSubscriptionSettingsEntry) {
        guard self.quota.setSubscriptionVisible(true, token: entry.id) else {
            return
        }
        let feedback = SubscriptionLayoutInteraction.show(
            token: entry.id,
            name: entry.name,
            isConnected: entry.isConnected
        )
        if case .settingsEntry(let token) = feedback.focus {
            self.focusedEntry = token
        }
        SubscriptionLayoutInteraction.announce(feedback.announcement)
    }

    private func status(_ entry: QuotaSubscriptionSettingsEntry) -> String {
        if entry.isHidden {
            return "Hidden · Checks paused"
        }
        if !entry.isConnected {
            return "Shown in panel · Connection required"
        }
        return "Shown in panel"
    }
}
