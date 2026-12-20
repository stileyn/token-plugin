import SwiftUI
import UniformTypeIdentifiers

struct QuotaClientSettingsView: View {
    @ObservedObject var quota: QuotaCoordinator
    @State private var kind = QuotaClientKind.codex
    @State private var executable: URL?
    @State private var showsPicker = false
    @State private var replacingID: UUID?

    private var current: QuotaConnectionState? {
        self.quota.orderedConnections.first { $0.connection.clientBinding?.kind == self.kind }
    }

    private var isSelectedClientConnecting: Bool {
        guard let executable = self.executable else {
            return false
        }
        return self.quota.setup.isConnecting(
            source: .client(.init(url: executable, kind: self.kind))
        )
    }

    private var isSelectedClientHidden: Bool {
        self.quota.subscriptionLayout.isHidden(
            QuotaSubscriptionID.client(self.kind).token
        )
    }

    var body: some View {
        VStack(alignment: .leading) {
            Picker("Limits client", selection: self.$kind) {
                ForEach(QuotaClientKind.allCases) { client in
                    Text(client.rawValue).tag(client)
                }
            }
            .disabled(self.quota.setup.isConnecting)
            .accessibilityIdentifier("quota-client-kind")
            self.disclosure
            self.selection
            if let status = self.quota.setup.message(
                source:
                    self.executable.map { .client(.init(url: $0, kind: self.kind)) }
            ) {
                Text(status)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quota-setup-status")
            }
        }
        .fileImporter(isPresented: self.$showsPicker, allowedContentTypes: [.data]) { result in
            if case .success(let url) = result {
                self.replacingID = nil
                self.executable = url
            }
        }
        .onChange(of: self.kind) {
            self.executable = nil
            self.replacingID = nil
        }
        .onChange(of: self.current?.id) { self.replacingID = nil }
        .dashboardLayoutFrame("quota-client-setup")
    }

    private var disclosure: some View {
        VStack(alignment: .leading) {
            Text("Supported version \(self.kind.version)")
                .font(.caption)
            Text(self.kind.disclosure)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Text(
                """
                Select a native executable you trust. Signature integrity does not prove its publisher,
                notarization or online revocation. Normal macOS launch policy applies.
                Configured client endpoints may be contacted. Reconnect after relaunch or account changes.
                """
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var selection: some View {
        VStack(alignment: .leading) {
            HStack {
                Button("Select executable…") { self.showsPicker = true }
                    .disabled(self.quota.setup.isConnecting)
                    .accessibilityIdentifier("quota-select-client")
                if let executable {
                    Text(executable.path).font(.caption).textSelection(.enabled).fixedSize(
                        horizontal: false,
                        vertical: true
                    )
                }
            }
            if let current = self.current { self.replacement(current) }
            self.actions
        }
    }

    private var actions: some View {
        VStack(alignment: .leading) {
            HStack {
                Button("Connect & enable") { self.connect() }
                    .disabled(
                        self.executable == nil || self.quota.setup.isConnecting
                            || (self.current != nil && self.replacingID != self.current?.id)
                            || self.isSelectedClientHidden
                    )
                    .accessibilityIdentifier("quota-connect")
                if self.isSelectedClientConnecting {
                    Button("Cancel") { self.quota.cancelConnection() }
                        .accessibilityIdentifier("quota-cancel-connect")
                }
            }
            if self.isSelectedClientHidden {
                Text("Show this subscription in panel before connecting.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quota-client-hidden")
                    .dashboardLayoutFrame("quota-client-hidden")
            }
        }
    }

    private func replacement(_ current: QuotaConnectionState) -> some View {
        VStack(alignment: .leading) {
            if let hint = current.workspaceHint { Text(hint).font(.caption) }
            Toggle(
                "Replace current connection after verification",
                isOn: Binding(
                    get: { self.replacingID == current.id },
                    set: { self.replacingID = $0 ? current.id : nil }
                )
            )
            .disabled(self.quota.setup.isConnecting)
            .accessibilityIdentifier("quota-replace-client")
        }
    }

    private func connect() {
        guard let executable = self.executable else {
            return
        }
        let target = self.replacingID
        self.replacingID = nil
        _ = self.quota.connect(
            .client(.init(url: executable, kind: self.kind)),
            replacing: target
        )
    }
}
