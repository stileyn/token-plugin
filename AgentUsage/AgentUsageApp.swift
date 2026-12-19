import SwiftUI

@main
struct AgentUsageApp: App {
    @StateObject private var dashboard: DashboardModel
    private let menuBar: MenuBarController
    private let settings: SettingsWindowController

    var body: some Scene {
        Settings {
            SettingsView()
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
        let model = DashboardModel(snapshot: .current)
        let settingsController = SettingsWindowController()
        self.settings = settingsController
        self._dashboard = StateObject(wrappedValue: model)
        self.menuBar = MenuBarController(model: model, settings: settingsController)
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
}
