import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private enum Metrics {
        static let measurementWidth = 500.0
        static let measurementHeight = 500.0
    }

    private var window: NSWindow?
    private let model: DashboardModel

    #if DEBUG
        var testPlacement: ((NSWindow) -> Bool)?
    #endif

    init(model: DashboardModel) {
        self.model = model
        super.init()
    }

    func show() {
        if let window = self.window {
            window.makeKeyAndOrderFront(nil)
        } else {
            let hosting = NSHostingController(rootView: SettingsView(model: self.model))
            let newWindow = NSWindow(contentViewController: hosting)
            newWindow.title = "Agent Usage Settings"
            newWindow.styleMask = [.titled, .closable]
            newWindow.isReleasedWhenClosed = false
            newWindow.delegate = self
            newWindow.setContentSize(
                hosting.sizeThatFits(
                    in: CGSize(
                        width: Metrics.measurementWidth,
                        height: Metrics.measurementHeight
                    )
                )
            )
            #if DEBUG
                if let testPlacement = self.testPlacement {
                    guard testPlacement(newWindow) else {
                        return
                    }
                } else {
                    newWindow.center()
                }
            #else
                newWindow.center()
            #endif
            self.window = newWindow
            newWindow.makeKeyAndOrderFront(nil)
        }
        NSApplication.shared.activate()
    }

    func windowWillClose(_: Notification) {
        self.window = nil
    }
}

struct SettingsView: View {
    private enum Metrics {
        static let spacing = 12.0
        static let padding = 20.0
        static let width = 340.0
    }

    @ObservedObject var model: DashboardModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.spacing) {
                Text("Agent Usage Settings")
                    .font(.title3)
                    .fontWeight(.semibold)
                if let history = self.model.history {
                    LocalHistorySettingsView(history: history)
                    if let quota = self.model.quota {
                        Divider()
                        QuotaSubscriptionSettingsView(quota: quota)
                        Divider()
                        QuotaSettingsView(quota: quota)
                    }
                } else {
                    Text("This preview uses sample data. Settings are read-only.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Metrics.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: Metrics.width, alignment: .leading)
    }
}
