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
            allowedContentTypes: self.pickingSource == .codex ? [.folder] : [.data]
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
        let isCodex = kind == .codex
        return VStack(alignment: .leading) {
            Text("\(kind.rawValue) on this Mac")
                .font(.headline)
            Text(
                isCodex
                    ? "Select a local Codex home containing sessions or archived_sessions."
                    : "Select one local SQLite database. Its history stays on this Mac."
            )
            .fixedSize(horizontal: false, vertical: true)
            Toggle(
                "Read local \(kind.rawValue) history",
                isOn: Binding(
                    get: { self.history.selectedSource(kind)?.isEnabled == true },
                    set: { self.history.setEnabled($0, kind: kind) }
                )
            )
            .disabled(selected == nil)
            .accessibilityIdentifier(isCodex ? "local-codex-enabled" : "local-history-enabled")
            self.sourceActions(kind)
            if let summary = self.history.sourceSummaries[kind], summary.isStale {
                self.staleSummary(summary, kind: kind)
            }
        }
    }

    private func sourceActions(_ kind: LocalHistorySource) -> some View {
        let selected = self.history.selectedSource(kind)
        let isCodex = kind == .codex
        let removeID = isCodex ? "remove-codex-home" : "remove-local-database"
        return HStack {
            Button(isCodex ? "Choose home…" : "Choose database…") {
                self.pickingSource = kind
                self.showsFilePicker = true
            }
            .accessibilityIdentifier(isCodex ? "choose-codex-home" : "choose-local-database")
            Button("Remove") { self.history.remove(kind: kind) }
                .disabled(selected == nil && !self.history.isRefreshing)
                .accessibilityIdentifier(removeID)
        }
    }

    private func staleSummary(
        _ summary: LocalSourceSummary,
        kind: LocalHistorySource
    ) -> some View {
        VStack(alignment: .leading) {
            Text("Older snapshot — excluded from current totals")
            if summary.periods.allTime.tokensAvailable {
                let prefix = summary.periods.allTime.isLowerBound ? "At least " : ""
                Text("All time: \(prefix)\(summary.periods.allTime.tokens.formatted()) tokens")
            }
            Text("Last successful read \(summary.lastSuccessfulAt, style: .relative) ago")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("\(kind.rawValue)-stale-summary")
    }
}
