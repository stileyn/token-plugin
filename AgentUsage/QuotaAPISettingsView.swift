import SwiftUI

struct QuotaAPISettingsView: View {
    private enum Metrics {
        static let spacing = 8.0
    }

    @ObservedObject var quota: QuotaCoordinator
    @State private var kind = QuotaAPIKind.kimiChina
    @State private var key = ""
    @State private var replacingID: UUID?
    @State private var inputIssue: String?

    private var current: QuotaConnectionState? {
        self.quota.orderedConnections.first { $0.connection.apiBinding?.kind == self.kind }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            Picker("API provider", selection: self.$kind) {
                ForEach(QuotaAPIKind.allCases) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .disabled(self.quota.setup.isConnecting)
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
                .disabled(self.quota.setup.isConnecting)
                .accessibilityIdentifier("quota-api-key")
            if let current = self.current {
                self.replacement(current)
            }
            self.actions
            self.status
            self.savedKeys
        }
        .onChange(of: self.kind) {
            self.key = ""
            self.replacingID = nil
            self.inputIssue = nil
        }
        .onChange(of: self.current?.id) { self.replacingID = nil }
        .onChange(of: self.key) { self.inputIssue = nil }
        .dashboardLayoutFrame("quota-api-setup")
    }

    private var actions: some View {
        HStack {
            Button("Connect & enable") { self.connect() }
                .disabled(
                    self.key.isEmpty || self.quota.setup.isConnecting
                        || (self.current != nil && self.replacingID != self.current?.id)
                )
                .accessibilityIdentifier("quota-api-connect")
            if self.quota.setup.isConnecting {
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
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var savedKeys: some View {
        Group {
            if let issue = self.quota.setup.savedKeysIssue {
                Text(issue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quota-saved-keys-status")
            }
            ForEach(self.quota.setup.savedKeys) { entry in
                self.savedKey(entry)
            }
        }
    }

    private func savedKey(_ entry: QuotaSavedKey) -> some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            Text(entry.kind.displayName)
                .font(.caption)
            if entry.cleanupOnly {
                Text("Saved-key cleanup required")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button("Use saved key") {
                    _ = self.quota.connect(.saved(entry), replacing: nil)
                }
                .disabled(
                    self.quota.setup.isConnecting
                        || self.quota.connections.values.contains { state in
                            state.connection.apiBinding?.key.id == entry.id
                        }
                )
                .accessibilityIdentifier("quota-use-saved-\(entry.id)")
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
        .dashboardLayoutFrame("quota-saved-key-\(entry.id)")
    }

    private func replacement(_ current: QuotaConnectionState) -> some View {
        Toggle(
            "Replace current connection after verification",
            isOn: Binding(
                get: { self.replacingID == current.id },
                set: { self.replacingID = $0 ? current.id : nil }
            )
        )
        .disabled(self.quota.setup.isConnecting)
        .accessibilityIdentifier("quota-api-replace")
    }

    private func connect() {
        do {
            let binding = QuotaAPIBinding(
                kind: self.kind,
                key: try QuotaAPIKey(id: UUID(), value: self.key)
            )
            let target = self.replacingID
            self.replacingID = nil
            self.key = ""
            guard self.quota.connect(.api(binding), replacing: target) != nil else {
                self.inputIssue = "Connection already exists or the saved item is unavailable"
                return
            }
        } catch {
            self.inputIssue = "Enter a nonempty printable API key of at most 4,096 bytes"
        }
    }
}
