import SwiftUI

@main
struct AgentUsageApp: App {
    @StateObject private var dashboard: DashboardModel
    private let menuBar: MenuBarController
    private let settings: SettingsWindowController
    private let loginItem: LoginItemController

    var body: some Scene {
        Settings {
            SettingsView(
                model: self.dashboard,
                navigation: self.settings.navigation,
                loginItem: self.loginItem
            )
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
        let loginController = LoginItemController()
        self.loginItem = loginController
        let settingsController = SettingsWindowController(
            model: model,
            loginItem: loginController
        )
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
        let quota = QuotaCoordinator(
            initial: [],
            preferences: QuotaConsentPreferences(defaults: .standard),
            reader: Self.quotaReader(),
            policy: .standard,
            now: Date.init
        ) { try await Task.sleep(for: $0) }
        return DashboardModel(history: history, quota: quota)
    }

    private static func quotaReader() -> QuotaReader {
        let client = QuotaCLIReader(policy: .standard, processPolicy: .standard, now: Date.init)
        let api = QuotaAPIReader(
            policy: .standard,
            maximumWindows: QuotaRefreshPolicy.standard.maximumWindows,
            now: Date.init
        ) { .ephemeral }
        let secrets = QuotaKeychain(bundleIdentifier: Bundle.main.bundleIdentifier).store
        return QuotaReader(
            prepare: { request in
                switch request {
                case .client(let selection):
                    return try await client.prepare(selection.url, kind: selection.kind)

                case .api(let binding):
                    return try await QuotaPrepared(
                        binding: .api(binding),
                        reading: api.read(binding, expected: nil)
                    )

                case .saved:
                    throw QuotaSecretFailure.unavailable
                }
            },
            fetch: { connection in
                guard let identity = connection.expectedIdentity else {
                    throw QuotaFailure.authenticationRequired
                }
                switch connection.binding {
                case .client(let binding):
                    return try await client.read(binding, expected: identity)

                case .api(let binding):
                    return try await api.read(binding, expected: identity)

                case nil:
                    throw QuotaFailure.unsupported
                }
            },
            secrets: secrets,
            report: { connection in
                guard let identity = connection.expectedIdentity else {
                    throw QuotaFailure.authenticationRequired
                }
                switch connection.binding {
                case .client(let binding):
                    return try await client.report(binding, expected: identity)

                case .api(let binding):
                    return try await api.report(binding, expected: identity)

                case nil:
                    throw QuotaFailure.unsupported
                }
            }
        )
    }
}
