import SwiftUI

struct QuotaSettingsView: View {
    @ObservedObject var quota: QuotaCoordinator
    @State private var replacement: QuotaReplacementTarget?

    var body: some View {
        let connections = self.quota.orderedConnections
        return VStack(alignment: .leading) {
            Text("Account limits")
                .font(.headline)
            Text("Limit checks are separate from local history and usage reports.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(
                "Enabling reports reads each provider's own account usage for the verified "
                    + "connection and saves dates, counts and amounts on this Mac, partitioned "
                    + "by connection. Nothing is uploaded. Turning reports off or removing the "
                    + "connection deletes the saved aggregates. Limit checks stay separate."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("quota-reports-capability")
            if self.quota.connections.isEmpty {
                Text("No account connections configured")
                    .foregroundStyle(.secondary)
            }
            QuotaClientSettingsView(quota: self.quota)
            Divider()
            QuotaAPISettingsView(quota: self.quota, replacement: self.$replacement)
            ForEach(Array(connections.enumerated()), id: \.element.id) { index, state in
                self.connection(state, index: index + 1)
            }
        }
        .dashboardLayoutFrame("quota-settings")
    }

    private func connection(_ state: QuotaConnectionState, index: Int) -> some View {
        VStack(alignment: .leading) {
            Text("Connection \(index)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(state.connection.name)
                .font(.headline)
            self.identity(state)
            self.limitsControl(state)
            self.reportsControl(state)
            self.replacementControl(state)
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

    private func limitsControl(_ state: QuotaConnectionState) -> some View {
        Toggle(
            "Check usage limits",
            isOn: Binding(
                get: { self.quota.connections[state.id]?.isEnabled ?? false },
                set: { _ = self.quota.setEnabled($0, id: state.id) }
            )
        )
        .disabled(!state.canEnable)
        .accessibilityIdentifier("quota-enabled-\(state.id)")
    }

    private func reportsControl(_ state: QuotaConnectionState) -> some View {
        VStack(alignment: .leading) {
            Toggle(
                "Enable account usage reports",
                isOn: Binding(
                    get: { self.quota.connections[state.id]?.isReportsEnabled ?? false },
                    set: { _ = self.quota.setReportsEnabled($0, id: state.id) }
                )
            )
            .disabled(!state.canEnable)
            .accessibilityIdentifier("quota-reports-\(state.id)")
            Text(state.reportStatusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("quota-reports-status-\(state.id)")
        }
    }

    private func identity(_ state: QuotaConnectionState) -> some View {
        Group {
            if state.connection.clientBinding == nil {
                Text(state.connection.disclosure).font(.caption).fixedSize(
                    horizontal: false,
                    vertical: true
                )
            } else {
                Text("Direct client connection · Consent ends when the app quits").font(.caption)
            }
            if let hint = state.workspaceHint {
                Text(hint)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func replacementControl(_ state: QuotaConnectionState) -> some View {
        Group {
            if let binding = state.connection.apiBinding {
                let hidden = self.quota.subscriptionLayout.isHidden(state.subscriptionID)
                Toggle(
                    "Replace this connection on next Add",
                    isOn: Binding(
                        get: { self.replacement?.id == state.id },
                        set: { selected in
                            self.replacement =
                                selected
                                ? QuotaReplacementTarget(id: state.id, kind: .api(binding.kind))
                                : nil
                        }
                    )
                )
                .disabled(self.quota.setup.isConnecting || hidden)
                .accessibilityIdentifier("quota-api-replace-\(state.id)")
                if hidden {
                    Text("Show this subscription in panel before replacing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("quota-replace-hidden-\(state.id)")
                        .dashboardLayoutFrame("quota-replace-hidden-\(state.id)")
                } else if state.savedKey != nil {
                    Text("Replacement also removes this connection's saved key.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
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
