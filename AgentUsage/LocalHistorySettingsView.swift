import SwiftUI
import UniformTypeIdentifiers

private struct LocalHistoryStoreRow: View {
    @ObservedObject var history: LocalHistoryCoordinator
    let key: LocalHistoryStoreKey
    let store: LocalHistoryStore
    let location: URL?

    private var path: String { self.location?.path ?? "Saved local location unavailable" }

    var body: some View {
        VStack(alignment: .leading) {
            Text(self.path)
                .font(.caption)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Toggle(
                    "Read this store",
                    isOn: Binding(
                        get: { self.store.isEnabled },
                        set: { self.history.setEnabled($0, key: self.key) }
                    )
                )
                .accessibilityLabel("Read \(self.key.kind.rawValue) history at \(self.path)")
                .accessibilityIdentifier("\(self.key.kind.settingsPrefix)-\(self.key.id)-enabled")
                Button("Remove") { self.history.remove(key: self.key) }
                    .accessibilityIdentifier(
                        "remove-\(self.key.kind.settingsPrefix)-\(self.key.id)"
                    )
            }
            .disabled(self.history.blockedSources[self.key.kind] != nil)
            if let issue = self.history.storeIssues[self.key] {
                Text(issue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let summary = self.history.sourceSummaries[self.key], summary.isStale {
                self.staleSummary(summary)
            }
        }
    }

    private func staleSummary(_ summary: LocalSourceSummary) -> some View {
        VStack(alignment: .leading) {
            Text("Older contribution — excluded from current totals")
            let prefix = summary.isLowerBound ? "At least " : ""
            Text("All time: \(prefix)\(summary.tokens.formatted()) tokens")
            Text("Last successful read \(summary.lastSuccessfulAt, style: .relative) ago")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("\(self.key.kind.settingsPrefix)-\(self.key.id)-stale-summary")
    }
}

struct LocalHistorySettingsView: View {
    @ObservedObject var history: LocalHistoryCoordinator
    @State private var showsFilePicker = false
    @State private var pickingSource = LocalHistorySource.openCode
    @State private var locations: [LocalHistoryStoreKey: URL] = [:]
    @State private var pendingReset: LocalHistorySource?

    var body: some View {
        VStack(alignment: .leading) {
            ForEach(LocalHistorySource.allCases, id: \.self) { kind in
                self.sourceSection(kind)
                Divider()
            }
            LocalProviderAliasSettingsView(history: self.history)
            Divider()
            LocalSourceDiscoveryView(history: self.history)
            Divider()
            Button("Refresh local history") { self.history.refresh() }
                .disabled(self.history.isRefreshing || !self.history.hasEnabledSource)
                .accessibilityIdentifier("refresh-local-history")
            Text(self.history.status)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("local-source-status")
            Text("Local stores are separate from account connections.")
                .foregroundStyle(.secondary)
        }
        .task(id: self.history.sources) {
            let resolved = try? await self.history.locations().locations
            guard !Task.isCancelled else {
                return
            }
            self.locations = resolved ?? [:]
        }
        .fileImporter(
            isPresented: self.$showsFilePicker,
            allowedContentTypes: self.pickingSource == .openCode ? [.data] : [.folder]
        ) { result in
            switch result {
            case .success(let url):
                self.history.add(url, kind: self.pickingSource)

            case .failure:
                self.history.selectionFailed()
            }
        }
        .confirmationDialog(
            "Reset source settings?",
            isPresented: Binding(
                get: { self.pendingReset != nil },
                set: { if !$0 { self.pendingReset = nil } }
            ),
            titleVisibility: .visible,
            presenting: self.pendingReset
        ) { kind in
            Button("Reset \(kind.rawValue) settings", role: .destructive) {
                self.pendingReset = nil
                _ = self.history.resetBlockedSource(kind)
            }
            Button("Cancel", role: .cancel) { self.pendingReset = nil }
        } message: { kind in
            Text(
                "Removes only Agent Usage's saved \(kind.rawValue) source choices. "
                    + "Client files and settings are not changed."
            )
        }
    }

    private func sourceSection(_ kind: LocalHistorySource) -> some View {
        VStack(alignment: .leading) {
            Text("\(kind.rawValue) on this Mac").font(.headline)
            Text(kind.selectionHint).fixedSize(horizontal: false, vertical: true)
            Button(kind == .openCode ? "Add database…" : "Add home…") {
                self.pickingSource = kind
                self.showsFilePicker = true
            }
            .disabled(self.history.isRefreshing || self.history.blockedSources[kind] != nil)
            .accessibilityIdentifier("add-\(kind.settingsLocation)")
            if let reason = self.history.blockedSources[kind] {
                VStack(alignment: .leading) {
                    Text("\(reason). Saved choices were left unchanged.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Reset saved settings…") {
                        self.pendingReset = kind
                    }
                    .accessibilityIdentifier("reset-\(kind.settingsPrefix)-source")
                }
            }
            ForEach(self.history.selectedStores(kind)) { store in
                let key = LocalHistoryStoreKey(kind: kind, id: store.id)
                LocalHistoryStoreRow(
                    history: self.history,
                    key: key,
                    store: store,
                    location: self.locations[key]
                )
            }
        }
    }
}
