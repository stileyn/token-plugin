import SwiftUI

@main
struct AgentUsageApp: App {
    @StateObject private var dashboard: DashboardModel
    private let menuBar: MenuBarController
    private let settings: SettingsWindowController

    var body: some Scene {
        Settings {
            SettingsView(model: self.dashboard)
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    self.settings.show()
                }
            }
        }
    }

    init() {
        let model: DashboardModel
        #if DEBUG
            if SyntheticDashboardConfiguration.isEnabled {
                model = DashboardModel(snapshot: .current)
            } else {
                model = Self.localModel()
            }
        #else
            model = Self.localModel()
        #endif
        let settingsController = SettingsWindowController(model: model)
        self.settings = settingsController
        self._dashboard = StateObject(wrappedValue: model)
        self.menuBar = MenuBarController(model: model, settings: settingsController)
        model.history?.start()
        model.quota?.refresh()
        #if DEBUG
            let placesSettings =
                ProcessInfo.processInfo.environment[SettingsTestPlacement.environmentKey]
                == SettingsTestPlacement.enabledValue
            if placesSettings {
                settingsController.testPlacement = { [weak menuBar = self.menuBar] window in
                    guard let menuBar, let button = menuBar.statusItem.button,
                        let anchorWindow = button.window, let screen = anchorWindow.screen,
                        let frame = SettingsTestPlacement.frame(
                            windowFrame: window.frame,
                            anchorFrame: anchorWindow.convertToScreen(
                                button.convert(button.bounds, to: nil)
                            ),
                            visibleFrame: screen.visibleFrame,
                            obstructionFrame: menuBar.popover.isShown
                                ? menuBar.popover.contentViewController?.view.window?.frame : nil
                        )
                    else {
                        return false
                    }
                    window.setFrame(frame, display: false)
                    return true
                }
            }
        #endif
    }

    private static func localModel() -> DashboardModel {
        let preferences = LocalSourcePreferences(defaults: .standard)
        let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("AgentUsage/LocalHistory-v1.sqlite")
        let reader = LocalHistoryReader(
            limits: LocalHistoryReader.standardLimits,
            cacheURL: cacheURL
        )
        let history = LocalHistoryCoordinator(preferences: preferences, reader: reader)
        let client = QuotaCLIReader(policy: .standard, processPolicy: .standard, now: Date.init)
        let quota = QuotaCoordinator(
            initial: [],
            preferences: QuotaConsentPreferences(defaults: .standard),
            reader: QuotaReader(
                prepare: { try await client.prepare($0, kind: $1) },
                fetch: { connection in
                    guard let binding = connection.clientBinding,
                        let identity = connection.expectedIdentity
                    else {
                        throw QuotaFailure.unsupported
                    }
                    return try await client.read(binding, expected: identity)
                }
            ),
            policy: .standard,
            now: Date.init
        ) { try await Task.sleep(for: $0) }
        return DashboardModel(history: history, quota: quota)
    }
}
