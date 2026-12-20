import SwiftUI

struct QuotaSettingsView: View {
    @ObservedObject var quota: QuotaCoordinator

    var body: some View {
        VStack(alignment: .leading) {
            Text("Account limits")
                .font(.headline)
            Text("Limit checks are separate from local history and usage reports.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if self.quota.connections.isEmpty {
                Text("No account connections configured")
                    .foregroundStyle(.secondary)
            }
            QuotaClientSettingsView(quota: self.quota)
            Divider()
            QuotaAPISettingsView(quota: self.quota)
            ForEach(self.quota.orderedConnections) { state in
                self.connection(state)
            }
        }
        .dashboardLayoutFrame("quota-settings")
    }

    private func connection(_ state: QuotaConnectionState) -> some View {
        VStack(alignment: .leading) {
            Text(state.connection.name)
                .font(.headline)
            if state.connection.clientBinding == nil {
                Text(state.connection.disclosure).font(.caption).fixedSize(
                    horizontal: false,
                    vertical: true
                )
            } else {
                Text("Direct client connection · Consent ends when the app quits").font(.caption)
                if let hint = state.workspaceHint { Text(hint).font(.caption) }
            }
            Toggle(
                "Check usage limits",
                isOn: Binding(
                    get: { self.quota.connections[state.id]?.isEnabled ?? false },
                    set: { self.quota.setEnabled($0, id: state.id) }
                )
            )
            .disabled(!state.canEnable)
            .accessibilityIdentifier("quota-enabled-\(state.id)")
            self.savedKeyControls(state)
            HStack {
                Button("Check limits") { self.quota.refresh(state.id) }
                    .disabled(!state.isEligible)
                    .accessibilityIdentifier("quota-refresh-\(state.id)")
                Button("Disconnect") { self.quota.disconnect(state.id) }
                    .accessibilityIdentifier("quota-remove-\(state.id)")
            }
            self.details(state)
        }
        .dashboardLayoutFrame("quota-setting-\(state.id)")
    }

    private func savedKeyControls(_ state: QuotaConnectionState) -> some View {
        Group {
            if state.connection.apiBinding != nil {
                if let savedKey = state.savedKey {
                    Button("Forget saved key") {
                        _ = self.quota.forgetKey(savedKey)
                    }
                    .accessibilityIdentifier("quota-forget-connection-\(state.id)")
                } else {
                    Button("Save key") {
                        _ = self.quota.saveKey(state.id)
                    }
                    .disabled(!state.canEnable || self.quota.setup.isSavingKey)
                    .accessibilityIdentifier("quota-save-key-\(state.id)")
                }
                if let message = self.quota.setup.keyStatus(state) {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("quota-key-status-\(state.id)")
                }
            }
        }
    }

    private func details(_ state: QuotaConnectionState) -> some View {
        VStack(alignment: .leading) {
            Text(state.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("quota-status-\(state.id)")
            if let checked = state.lastSuccessfulCheck {
                Text(
                    "Last successful check \(checked.formatted(date: .abbreviated, time: .shortened))"
                )
                .font(.caption)
            }
            if let retry = state.retryAt {
                Text("Next check after \(retry.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
            }
            Text(state.connection.fallback)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
