import AppKit
import SwiftUI

struct LoginItemSettingsView: View {
    private enum Metrics {
        static let spacing = 6.0
    }

    @ObservedObject var controller: LoginItemController

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            Text("Launch at login")
                .font(.headline)
            self.toggle
            self.statusRow
            self.detail
            if let message = self.controller.message {
                Text(message)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("login-item-message")
            }
            if self.controller.requiresReview {
                self.reviewButton
            }
            self.scope
        }
        .onAppear { self.controller.refresh() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            self.controller.refresh()
        }
        .dashboardLayoutFrame("login-item-settings")
    }

    private var toggle: some View {
        Toggle(
            "Launch Agent Usage at login",
            isOn: Binding(
                get: { self.controller.isOn },
                set: { self.controller.setEnabled($0) }
            )
        )
        .accessibilityIdentifier("login-item-toggle")
    }

    private var statusRow: some View {
        HStack {
            Text(self.controller.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("login-item-status")
            Spacer()
            Button("Refresh status") { self.controller.refresh() }
                .accessibilityIdentifier("login-item-refresh")
        }
    }

    private var detail: some View {
        Text(self.controller.detailText)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("login-item-detail")
    }

    private var reviewButton: some View {
        Button("Review in System Settings…") {
            self.controller.openSystemSettings()
        }
        .accessibilityIdentifier("login-item-open-settings")
    }

    private var scope: some View {
        Text(
            "Default off. Changes only Agent Usage in macOS Login Items & Extensions; "
                + "other login items are not changed."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("login-item-scope")
    }
}
