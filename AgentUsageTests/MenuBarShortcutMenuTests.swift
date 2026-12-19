import AppKit
import Testing

@MainActor
struct MenuBarShortcutMenuTests {
    @Test
    func menuContainsNativeQuickActionsInContractOrder() {
        let target = NSObject()
        let refreshAction = NSSelectorFromString("refresh")
        let settingsAction = NSSelectorFromString("settings")
        let quitAction = NSSelectorFromString("quit")
        let menu = MenuBarShortcutMenu.make(
            target: target,
            refreshAction: refreshAction,
            settingsAction: settingsAction,
            quitAction: quitAction
        )
        #expect(menu.autoenablesItems == false)
        #expect(menu.items.count == 4)
        #expect(menu.items[0].title == "Refresh")
        #expect(menu.items[1].title == "Settings…")
        #expect(menu.items[2].isSeparatorItem)
        #expect(menu.items[3].title == "Quit")
        #expect(menu.items[0].action == refreshAction)
        #expect(menu.items[1].action == settingsAction)
        #expect(menu.items[3].action == quitAction)
        #expect(menu.items.allSatisfy { $0.isSeparatorItem || $0.isEnabled })
        #expect(menu.items[0].target === target)
        #expect(menu.items[1].target === target)
        #expect(menu.items[3].target === target)
    }

    @Test
    func primaryAndOutsideEventsPassThrough() {
        #expect(
            MenuBarShortcutRouter.route(
                kind: .primary,
                eventIsOnItemWindow: true,
                locationIsInsideItem: true
            ) == .passThrough
        )
        #expect(
            MenuBarShortcutRouter.route(
                kind: .other,
                eventIsOnItemWindow: true,
                locationIsInsideItem: true
            ) == .passThrough
        )
        for kind in [MenuBarShortcutEventKind.secondary, .controlSecondary] {
            #expect(
                MenuBarShortcutRouter.route(
                    kind: kind,
                    eventIsOnItemWindow: false,
                    locationIsInsideItem: true
                ) == .passThrough
            )
            #expect(
                MenuBarShortcutRouter.route(
                    kind: kind,
                    eventIsOnItemWindow: true,
                    locationIsInsideItem: false
                ) == .passThrough
            )
        }
    }

    @Test
    func rightAndControlClickInsideTheItemSelectOnlyTheMenu() {
        #expect(
            MenuBarShortcutRouter.route(
                kind: .secondary,
                eventIsOnItemWindow: true,
                locationIsInsideItem: true
            ) == .presentMenu
        )
        #expect(
            MenuBarShortcutRouter.route(
                kind: .controlSecondary,
                eventIsOnItemWindow: true,
                locationIsInsideItem: true
            ) == .presentMenu
        )
    }

    @Test
    func cancellationSendsNothingAndEachSelectionDispatchesOnce() {
        var refreshCount = 0
        var settingsCount = 0
        var quitCount = 0
        let dispatcher = MenuBarShortcutDispatcher(
            refresh: { refreshCount += 1 },
            settings: { settingsCount += 1 },
            quit: { quitCount += 1 }
        )
        dispatcher.perform(nil)
        #expect(refreshCount == 0)
        #expect(settingsCount == 0)
        #expect(quitCount == 0)

        dispatcher.perform(.refresh)
        dispatcher.perform(.settings)
        dispatcher.perform(.quit)
        #expect(refreshCount == 1)
        #expect(settingsCount == 1)
        #expect(quitCount == 1)
    }

    @Test
    func pendingRefreshDoesNotStartDuplicateWork() async throws {
        let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        #expect(model.refresh())
        #expect(model.isRefreshing)
        #expect(!model.refresh())

        for _ in 0..<200 {
            if !model.isRefreshing {
                break
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!model.isRefreshing)
    }

    private func makeTestWindow() -> NSWindow {
        NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
    }

    @Test
    func escapePassesThroughWhenPanelHidden() {
        let panelWindow = self.makeTestWindow()
        #expect(
            MenuBarShortcutRouter.escapeKeyDecision(
                isPanelShown: false,
                characters: "\u{1b}",
                modifierFlags: [],
                windows: MenuBarEscapeWindows(
                    event: panelWindow,
                    panel: panelWindow,
                    key: panelWindow
                )
            ) == .passThrough
        )
    }

    @Test
    func escapePassesThroughForOtherWindows() {
        let panelWindow = self.makeTestWindow()
        let otherWindow = self.makeTestWindow()
        #expect(
            MenuBarShortcutRouter.escapeKeyDecision(
                isPanelShown: true,
                characters: "\u{1b}",
                modifierFlags: [],
                windows: MenuBarEscapeWindows(
                    event: otherWindow,
                    panel: panelWindow,
                    key: panelWindow
                )
            ) == .passThrough
        )
    }

    @Test
    func escapePassesThroughWithAbsentWindows() {
        let panelWindow = self.makeTestWindow()
        #expect(
            MenuBarShortcutRouter.escapeKeyDecision(
                isPanelShown: true,
                characters: "\u{1b}",
                modifierFlags: [],
                windows: MenuBarEscapeWindows(
                    event: nil,
                    panel: panelWindow,
                    key: panelWindow
                )
            ) == .passThrough
        )
        #expect(
            MenuBarShortcutRouter.escapeKeyDecision(
                isPanelShown: true,
                characters: "\u{1b}",
                modifierFlags: [],
                windows: MenuBarEscapeWindows(
                    event: panelWindow,
                    panel: nil,
                    key: panelWindow
                )
            ) == .passThrough
        )
    }

    @Test
    func escapePassesThroughWithModifiers() {
        let panelWindow = self.makeTestWindow()
        #expect(
            MenuBarShortcutRouter.escapeKeyDecision(
                isPanelShown: true,
                characters: "\u{1b}",
                modifierFlags: .command,
                windows: MenuBarEscapeWindows(
                    event: panelWindow,
                    panel: panelWindow,
                    key: panelWindow
                )
            ) == .passThrough
        )
    }

    @Test
    func escapePassesThroughForNonEscapeCharacters() {
        let panelWindow = self.makeTestWindow()
        #expect(
            MenuBarShortcutRouter.escapeKeyDecision(
                isPanelShown: true,
                characters: "a",
                modifierFlags: [],
                windows: MenuBarEscapeWindows(
                    event: panelWindow,
                    panel: panelWindow,
                    key: panelWindow
                )
            ) == .passThrough
        )
    }

    @Test
    func escapePassesThroughForNonKeyWindow() {
        let panelWindow = self.makeTestWindow()
        #expect(!panelWindow.isKeyWindow)
        #expect(
            MenuBarShortcutRouter.escapeKeyDecision(
                isPanelShown: true,
                characters: "\u{1b}",
                modifierFlags: [],
                windows: MenuBarEscapeWindows(
                    event: panelWindow,
                    panel: panelWindow,
                    key: nil
                )
            ) == .passThrough
        )
    }
}
