import SwiftUI

struct LocalProviderAliasSettingsView: View {
    private enum Metrics {
        static let spacing = 6.0
    }

    @ObservedObject var history: LocalHistoryCoordinator
    @State private var identifier = ""
    @State private var targetID = LocalProvider.aliasTargets[0].id
    @State private var inputIssue: String?

    private var selectedProvider: LocalProvider {
        LocalProvider.aliasTarget(withID: self.targetID) ?? LocalProvider.aliasTargets[0]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            Text("OpenCode provider aliases")
                .font(.headline)
            Text(
                "Map custom OpenCode provider IDs to an existing provider for local totals only. "
                    + "Aliases never change limit checks, reports or plan access."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if let issue = self.history.providerAliasIssue {
                Text(issue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("provider-alias-storage-issue")
                Button("Reset saved aliases") {
                    self.inputIssue = nil
                    _ = self.history.resetProviderAliases()
                }
                .accessibilityIdentifier("reset-provider-aliases")
            } else {
                self.aliasRows
                TextField("Custom OpenCode provider ID", text: self.$identifier)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("provider-alias-identifier")
                Picker("Maps to", selection: self.$targetID) {
                    ForEach(LocalProvider.aliasTargets, id: \.id) { provider in
                        Text(provider.name).tag(provider.id)
                    }
                }
                .accessibilityIdentifier("provider-alias-target")
                Button("Apply alias") { self.apply() }
                    .accessibilityIdentifier("provider-alias-apply")
                if let issue = self.inputIssue {
                    Text(issue)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("provider-alias-input-issue")
                }
            }
            Text(
                "Reset removes only Agent Usage's saved alias choices. "
                    + "Client files and settings are not changed."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .dashboardLayoutFrame("provider-alias-settings")
    }

    @ViewBuilder private var aliasRows: some View {
        ForEach(self.history.customProviderAliases, id: \.identifier) { alias in
            HStack(alignment: .firstTextBaseline) {
                Text("\(alias.identifier) → \(alias.provider.name)")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Remove") { self.remove(alias) }
                    .accessibilityIdentifier("remove-provider-alias-\(alias.identifier)")
            }
        }
    }

    private func apply() {
        do {
            _ = try self.history.saveProviderAlias(
                identifier: self.identifier,
                provider: self.selectedProvider
            )
            self.identifier = ""
            self.inputIssue = nil
        } catch {
            self.inputIssue =
                (error as? LocalProviderAliasError)?.message
                ?? "Could not save the provider alias."
        }
    }

    private func remove(_ alias: LocalProviderAlias) {
        do {
            _ = try self.history.removeProviderAlias(identifier: alias.identifier)
            self.inputIssue = nil
        } catch {
            self.inputIssue =
                (error as? LocalProviderAliasError)?.message
                ?? "Could not remove the provider alias."
        }
    }
}
