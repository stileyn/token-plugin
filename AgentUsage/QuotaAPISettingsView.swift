import SwiftUI

struct QuotaAPISettingsView: View {
    private enum Metrics {
        static let spacing = 8.0
    }

    @ObservedObject var quota: QuotaCoordinator
    @Binding var replacement: QuotaReplacementTarget?
    @State private var kind = QuotaAPIKind.kimiChina
    @State private var key = ""
    @State private var inputIssue: String?

    private var isManualConnecting: Bool {
        self.quota.setup.isConnecting(source: .api(self.kind))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            Picker("API provider", selection: self.$kind) {
                ForEach(QuotaAPIKind.allCases) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .disabled(self.isManualConnecting)
            .accessibilityIdentifier("quota-api-kind")
            Text("Supported version \(self.kind.version)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(self.kind.disclosure)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SecureField("API key", text: self.$key)
                .textFieldStyle(.roundedBorder)
                .disabled(self.isManualConnecting)
                .accessibilityIdentifier("quota-api-key")
            self.replacementNotice
            self.actions
            self.status
            self.savedKeys
        }
        .onChange(of: self.kind) { self.kindChanged() }
        .onChange(of: self.replacement) { self.replacementChanged() }
        .onChange(of: self.quota.orderedConnections.map(\.id)) { self.connectionsChanged() }
        .onChange(of: self.key) { self.inputIssue = nil }
        .dashboardLayoutFrame("quota-api-setup")
    }

    private var replacementAvailability: QuotaReplacementTarget.Availability? {
        guard let target = self.replacement else {
            return nil
        }
        return target.availability(
            in: self.quota.connections,
            expectedKind: .api(self.kind),
            layout: self.quota.subscriptionLayout
        )
    }

    private var replacementNotice: some View {
        Group {
            if let target = self.replacement {
                let current = target.current(
                    in: self.quota.connections,
                    expectedKind: .api(self.kind)
                )
                if self.replacementAvailability == .hidden {
                    Text("Show this subscription in panel before replacing it.")
                        .accessibilityIdentifier("quota-replacement-hidden")
                        .dashboardLayoutFrame("quota-replacement-hidden")
                } else if let current {
                    Text("Replacing \(self.label(for: target.id)) after verification.")
                    if current.savedKey != nil {
                        Text("Its pinned saved copy will be removed.")
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        HStack {
            Button(self.replacement == nil ? "Add & enable" : "Replace & enable") {
                self.connect()
            }
            .disabled(
                self.key.isEmpty || self.quota.setup.isConnecting
                    || self.replacementAvailability == .hidden
            )
            .accessibilityIdentifier("quota-api-connect")
            if self.isManualConnecting {
                Button("Cancel") { self.quota.cancelConnection() }
                    .accessibilityIdentifier("quota-api-cancel-connect")
            }
        }
    }

    private var status: some View {
        Group {
            if let issue = self.inputIssue {
                Text(issue)
                    .accessibilityIdentifier("quota-api-input-status")
            } else if let message = self.quota.setup.message(source: .api(self.kind)) {
                Text(message)
                    .accessibilityIdentifier("quota-api-setup-status")
            }
            Text(self.kind.fallback)
                .accessibilityIdentifier("quota-api-fallback")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var savedKeys: some View {
        let entries = self.quota.setup.savedKeys
        return Group {
            if let issue = self.quota.setup.savedKeysIssue {
                Text(issue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quota-saved-keys-status")
            }
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                self.savedKey(entry, index: index + 1)
            }
        }
    }

    private func savedKey(_ entry: QuotaSavedKey, index: Int) -> some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            Text("\(entry.kind.displayName) · Saved \(index)")
                .font(.caption)
            if entry.cleanupOnly {
                Text("Saved-key cleanup required")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                self.savedConnectControls(entry)
            }
            self.savedKeyActions(entry)
        }
        .dashboardLayoutFrame("quota-saved-key-\(entry.id)")
    }

    private func savedConnectControls(_ entry: QuotaSavedKey) -> some View {
        let hidden = self.quota.subscriptionLayout.isHidden(
            QuotaSubscriptionID.api(kind: entry.kind, id: entry.id).token
        )
        return Group {
            Text(entry.kind.disclosure)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Use saved key & enable checks") {
                _ = self.quota.connect(.saved(entry), replacing: nil)
            }
            .disabled(
                self.quota.setup.isConnecting
                    || self.quota.connections.values.contains { state in
                        state.connection.apiBinding?.key.id == entry.id
                    }
                    || hidden
            )
            .accessibilityIdentifier("quota-use-saved-\(entry.id)")
            if hidden {
                Text("Show this subscription in panel before connecting.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quota-saved-hidden-\(entry.id)")
                    .dashboardLayoutFrame("quota-saved-hidden-\(entry.id)")
            }
        }
    }

    private func savedKeyActions(_ entry: QuotaSavedKey) -> some View {
        Group {
            Text(entry.kind.fallback)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if self.quota.setup.isConnecting(source: .saved(entry)) {
                Button("Cancel") { self.quota.cancelConnection() }
                    .accessibilityIdentifier("quota-cancel-saved-\(entry.id)")
            }
            Button("Forget saved key") {
                _ = self.quota.forgetKey(entry)
            }
            .accessibilityIdentifier("quota-forget-saved-\(entry.id)")
            if let message = self.quota.setup.savedKeyStatus(entry) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quota-saved-status-\(entry.id)")
            }
        }
    }

    private func label(for id: UUID) -> String {
        guard let index = self.quota.orderedConnections.firstIndex(where: { $0.id == id }) else {
            return "selected connection"
        }
        return "Connection \(index + 1)"
    }

    private func kindChanged() {
        self.key = ""
        self.inputIssue = nil
        if self.replacement?.kind != .api(self.kind) {
            self.replacement = nil
        }
    }

    private func replacementChanged() {
        guard let replacement, case .api(let selectedKind) = replacement.kind else {
            return
        }
        self.kind = selectedKind
    }

    private func connectionsChanged() {
        guard let replacement,
            !self.quota.connections.keys.contains(replacement.id)
        else {
            return
        }
        self.replacement = nil
        self.inputIssue = "The selected connection was removed. Nothing was replaced."
    }

    private func connect() {
        do {
            let binding = QuotaAPIBinding(
                kind: self.kind,
                key: try QuotaAPIKey(id: UUID(), value: self.key)
            )
            let target = self.replacement
            if target != nil, self.replacementAvailability != .available {
                if self.replacementAvailability == .hidden {
                    self.inputIssue = "Show this subscription in panel before replacing it."
                } else {
                    self.replacement = nil
                    self.inputIssue =
                        "The selected connection is unavailable. Nothing was replaced."
                }
                return
            }
            guard self.quota.connect(.api(binding), replacing: target?.id) != nil else {
                self.inputIssue =
                    target == nil
                    ? "Connection already exists or the saved item is unavailable"
                    : "The selected connection is unavailable. Nothing was replaced."
                return
            }
            self.replacement = nil
            self.key = ""
        } catch {
            self.inputIssue = "Enter a nonempty printable API key of at most 4,096 bytes"
        }
    }
}
