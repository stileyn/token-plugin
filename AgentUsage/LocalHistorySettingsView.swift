import SwiftUI
import UniformTypeIdentifiers

struct LocalHistorySettingsView: View {
    @ObservedObject var history: LocalHistoryCoordinator
    @State private var showsFilePicker = false

    var body: some View {
        VStack(alignment: .leading) {
            Text("OpenCode on this Mac")
                .font(.headline)
            Text("Select one local SQLite database. Its history stays on this Mac.")
                .fixedSize(horizontal: false, vertical: true)
            Toggle(
                "Read local OpenCode history",
                isOn: Binding(
                    get: { self.history.source?.isEnabled == true },
                    set: { self.history.setEnabled($0, kind: .openCode) }
                )
            )
            .disabled(self.history.source == nil)
            .accessibilityIdentifier("local-history-enabled")
            self.sourceActions
            Button("Refresh local history") { self.history.refresh() }
                .disabled(self.history.source?.isEnabled != true || self.history.isRefreshing)
                .accessibilityIdentifier("refresh-local-history")
            Text(self.history.status)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("local-source-status")
            Text("Usage reports and account limits are off.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .fileImporter(isPresented: self.$showsFilePicker, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url):
                self.history.choose(url, kind: .openCode)

            case .failure:
                self.history.selectionFailed()
            }
        }
    }

    private var sourceActions: some View {
        HStack {
            Button(self.history.source == nil ? "Choose database…" : "Replace database…") {
                self.showsFilePicker = true
            }
            .accessibilityIdentifier("choose-local-database")
            Button("Remove") { self.history.remove(kind: .openCode) }
                .disabled(self.history.source == nil && !self.history.isRefreshing)
                .accessibilityIdentifier("remove-local-database")
        }
    }
}
