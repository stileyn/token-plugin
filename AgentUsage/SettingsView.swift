import AppKit
import SwiftUI

enum SettingsDestination: Equatable, Hashable, Sendable {
    case subscriptions

    var anchorID: String {
        switch self {
        case .subscriptions:
            "settings-subscriptions-anchor"
        }
    }
}

struct SettingsRouteRequest: Equatable, Hashable, Sendable {
    let destination: SettingsDestination
    let token: Int
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published private(set) var request: SettingsRouteRequest?
    private var nextToken = 0

    func startOrdinaryWindow() {
        self.request = nil
    }

    @discardableResult
    func openSubscriptions() -> SettingsRouteRequest {
        self.nextToken &+= 1
        let route = SettingsRouteRequest(destination: .subscriptions, token: self.nextToken)
        self.request = route
        return route
    }

    func closeWindow() {
        self.request = nil
    }
}

enum SettingsOpenAction: Equatable, Sendable {
    case settings
    case subscriptions
}

struct SettingsWindowPlan: Equatable, Sendable {
    let resetNavigation: Bool
    let routeSubscriptions: Bool
}

enum SettingsRouting {
    static func plan(
        action: SettingsOpenAction,
        hasWindow: Bool
    ) -> SettingsWindowPlan {
        switch action {
        case .settings:
            SettingsWindowPlan(
                resetNavigation: !hasWindow,
                routeSubscriptions: false
            )

        case .subscriptions:
            SettingsWindowPlan(
                resetNavigation: false,
                routeSubscriptions: true
            )
        }
    }

    static func scrollAnchor(
        for destination: SettingsDestination,
        hasSubscriptions: Bool
    ) -> String? {
        guard hasSubscriptions else {
            return nil
        }
        switch destination {
        case .subscriptions:
            return destination.anchorID
        }
    }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private enum Metrics {
        static let measurementWidth = 500.0
        static let measurementHeight = 500.0
    }

    let navigation = SettingsNavigation()
    private var window: NSWindow?
    private let model: DashboardModel
    private let loginItem: LoginItemController?

    #if DEBUG
        var testPlacement: ((NSWindow) -> Bool)?
    #endif

    init(model: DashboardModel, loginItem: LoginItemController?) {
        self.model = model
        self.loginItem = loginItem
        super.init()
    }

    func show() {
        self.present(.settings)
    }

    func showSubscriptions() {
        self.present(.subscriptions)
    }

    private func present(_ action: SettingsOpenAction) {
        let plan = SettingsRouting.plan(action: action, hasWindow: self.window != nil)
        if plan.resetNavigation {
            self.navigation.startOrdinaryWindow()
        }
        if plan.routeSubscriptions {
            self.navigation.openSubscriptions()
        }
        if self.window == nil, !self.createWindow() {
            return
        }
        self.window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    private func createWindow() -> Bool {
        let hosting = NSHostingController(
            rootView: SettingsView(
                model: self.model,
                navigation: self.navigation,
                loginItem: self.loginItem
            )
        )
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
                    return false
                }
            } else {
                newWindow.center()
            }
        #else
            newWindow.center()
        #endif
        self.window = newWindow
        return true
    }

    func windowWillClose(_: Notification) {
        self.window = nil
        self.navigation.closeWindow()
    }

    func closeForQuit() {
        self.window?.close()
        self.window = nil
        self.navigation.closeWindow()
    }
}

struct SettingsView: View {
    private enum Metrics {
        static let spacing = 12.0
        static let padding = 20.0
        static let width = 340.0
    }

    @ObservedObject var model: DashboardModel
    @ObservedObject var navigation: SettingsNavigation
    let loginItem: LoginItemController?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                self.settingsContent
            }
            .task(id: self.navigation.request) {
                await self.scroll(to: proxy)
            }
        }
        .frame(width: Metrics.width, alignment: .leading)
    }

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            Text("Agent Usage Settings")
                .font(.title3)
                .fontWeight(.semibold)
            if let history = self.model.history {
                LocalHistorySettingsView(history: history)
                if let quota = self.model.quota {
                    Divider()
                    QuotaSubscriptionSettingsView(quota: quota)
                        .id(SettingsDestination.subscriptions.anchorID)
                    Divider()
                    QuotaSettingsView(quota: quota)
                }
                if let loginItem = self.loginItem {
                    Divider()
                    LoginItemSettingsView(controller: loginItem)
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

    init(
        model: DashboardModel,
        navigation: SettingsNavigation,
        loginItem: LoginItemController?
    ) {
        self._model = ObservedObject(wrappedValue: model)
        self._navigation = ObservedObject(wrappedValue: navigation)
        self.loginItem = loginItem
    }

    init(model: DashboardModel) {
        self.init(model: model, navigation: SettingsNavigation(), loginItem: nil)
    }

    private func scroll(to proxy: ScrollViewProxy) async {
        guard let request = self.navigation.request,
            self.model.history != nil, self.model.quota != nil,
            let anchor = SettingsRouting.scrollAnchor(
                for: request.destination,
                hasSubscriptions: true
            )
        else {
            return
        }
        await Task.yield()
        proxy.scrollTo(anchor, anchor: .top)
    }
}
