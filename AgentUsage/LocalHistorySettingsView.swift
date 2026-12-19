import SwiftUI
import UniformTypeIdentifiers

struct LocalHistorySettingsView: View {
    @ObservedObject var history: LocalHistoryCoordinator
    @State private var showsFilePicker = false
    @State private var pickingSource = LocalHistorySource.openCode

    var body: some View {
        VStack(alignment: .leading) {
            self.sourceSection(.openCode)
            Divider()
            self.sourceSection(.codex)
            Divider()
            self.sourceSection(.kimiCode)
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
            Text("Usage reports and account limits are off.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .fileImporter(
            isPresented: self.$showsFilePicker,
            allowedContentTypes: self.pickingSource == .openCode ? [.data] : [.folder]
        ) { result in
            switch result {
            case .success(let url):
                self.history.choose(url, kind: self.pickingSource)

            case .failure:
                self.history.selectionFailed()
            }
        }
    }

    private func sourceSection(_ kind: LocalHistorySource) -> some View {
        let selected = self.history.selectedSource(kind)
        return VStack(alignment: .leading) {
            Text("\(kind.rawValue) on this Mac")
                .font(.headline)
            Text(kind.selectionHint)
                .fixedSize(horizontal: false, vertical: true)
            Toggle(
                "Read local \(kind.rawValue) history",
                isOn: Binding(
                    get: { self.history.selectedSource(kind)?.isEnabled == true },
                    set: { self.history.setEnabled($0, kind: kind) }
                )
            )
            .disabled(selected == nil)
            .accessibilityIdentifier("\(kind.settingsPrefix)-enabled")
            self.sourceActions(kind)
            if let summary = self.history.sourceSummaries[kind], summary.isStale {
                self.staleSummary(summary, kind: kind)
            }
        }
    }

    private func sourceActions(_ kind: LocalHistorySource) -> some View {
        let selected = self.history.selectedSource(kind)
        let isDatabase = kind == .openCode
        return HStack {
            Button(isDatabase ? "Choose database…" : "Choose home…") {
                self.pickingSource = kind
                self.showsFilePicker = true
            }
            .accessibilityIdentifier("choose-\(kind.settingsLocation)")
            Button("Remove") { self.history.remove(kind: kind) }
                .disabled(selected == nil && !self.history.isRefreshing)
                .accessibilityIdentifier("remove-\(kind.settingsLocation)")
        }
    }

    private func staleSummary(
        _ summary: LocalSourceSummary,
        kind: LocalHistorySource
    ) -> some View {
        VStack(alignment: .leading) {
            Text("Older snapshot — excluded from current totals")
            let prefix = summary.isLowerBound ? "At least " : ""
            Text("All time: \(prefix)\(summary.tokens.formatted()) tokens")
            Text("Last successful read \(summary.lastSuccessfulAt, style: .relative) ago")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("\(kind.rawValue)-stale-summary")
    }
}
