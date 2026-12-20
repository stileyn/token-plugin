import AppKit

enum MenuBarShortcutEventKind {
    case primary
    case secondary
    case controlSecondary
    case other
}

enum MenuBarShortcutRoute {
    case passThrough
    case presentMenu
}

enum MenuBarShortcutKeyDecision {
    case consume
    case passThrough
}

struct MenuBarEscapeWindows {
    let event: NSWindow?
    let panel: NSWindow?
    let key: NSWindow?
}

enum MenuBarShortcutRouter {
    static func route(
        kind: MenuBarShortcutEventKind,
        eventIsOnItemWindow: Bool,
        locationIsInsideItem: Bool
    ) -> MenuBarShortcutRoute {
        guard eventIsOnItemWindow, locationIsInsideItem else {
            return .passThrough
        }
        switch kind {
        case .secondary, .controlSecondary:
            return .presentMenu

        case .primary, .other:
            return .passThrough
        }
    }

    @MainActor
    static func cancelPanel(
        model: DashboardModel,
        dragButtonPressed: Bool,
        showOverview: () -> Void,
        dismiss: () -> Void
    ) {
        if model.cancelSubscriptionDrag(dragButtonPressed: dragButtonPressed) {
            return
        }
        if model.selection.page == .statistics {
            showOverview()
        } else {
            dismiss()
        }
    }

    @MainActor
    static func outsideMouseDown(
        _ event: NSEvent,
        isPanelShown: Bool,
        panel: NSWindow?,
        isOnStatusItem: Bool,
        dismiss: () -> Void
    ) -> NSEvent {
        guard isPanelShown, !isOnStatusItem, let panel else {
            return event
        }
        var window = event.window
        while let current = window {
            if current === panel {
                return event
            }
            window = current.parent ?? current.sheetParent
        }
        dismiss()
        return event
    }

    @MainActor
    static func escapeKeyDecision(
        isPanelShown: Bool,
        characters: String?,
        modifierFlags: NSEvent.ModifierFlags,
        windows: MenuBarEscapeWindows
    ) -> MenuBarShortcutKeyDecision {
        guard isPanelShown, characters == "\u{1b}",
            modifierFlags.isDisjoint(with: .deviceIndependentFlagsMask),
            let panelWindow = windows.panel,
            let eventWindow = windows.event,
            eventWindow === panelWindow,
            windows.key === panelWindow
        else {
            return .passThrough
        }
        return .consume
    }
}

enum MenuBarShortcutCommand {
    case refresh
    case settings
    case quit
}

@MainActor
struct MenuBarShortcutDispatcher {
    let refresh: () -> Void
    let settings: () -> Void
    let quit: () -> Void

    func perform(_ command: MenuBarShortcutCommand?) {
        guard let command else {
            return
        }
        switch command {
        case .refresh:
            self.refresh()

        case .settings:
            self.settings()

        case .quit:
            self.quit()
        }
    }
}

@MainActor
struct QuitLifecycle {
    let cancelOwnedWork: () -> Void
    let removeRobot: () -> Void
    let terminate: () -> Void

    func perform() {
        self.cancelOwnedWork()
        self.removeRobot()
        self.terminate()
    }
}

@MainActor
enum MenuBarShortcutMenu {
    static func make(
        target: AnyObject,
        refreshAction: Selector,
        settingsAction: Selector,
        quitAction: Selector
    ) -> NSMenu {
        let menu = NSMenu(title: "Agent Usage")
        menu.autoenablesItems = false
        let refresh = NSMenuItem(
            title: "Refresh",
            action: refreshAction,
            keyEquivalent: ""
        )
        let settings = NSMenuItem(
            title: "Settings…",
            action: settingsAction,
            keyEquivalent: ""
        )
        let quit = NSMenuItem(
            title: "Quit",
            action: quitAction,
            keyEquivalent: ""
        )
        for item in [refresh, settings, quit] {
            item.target = target
            item.isEnabled = true
        }
        menu.addItem(refresh)
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(quit)
        return menu
    }
}
