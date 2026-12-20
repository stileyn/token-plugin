import AppKit

@MainActor
extension MenuBarController {
    func installShortcutMenuMonitor() {
        guard self.shortcutEventMonitor == nil else {
            return
        }
        self.shortcutEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.rightMouseDown, .leftMouseDown, .otherMouseDown, .keyDown]
        ) { [weak self] event in
            guard let self else {
                return event
            }
            return self.handleShortcutEvent(event)
        }
    }

    private func handleShortcutEvent(_ event: NSEvent) -> NSEvent? {
        if event.type == .keyDown {
            return self.handlePanelKeyEvent(event)
        }
        guard let button = self.statusItem.button else {
            return event
        }
        let location = button.convert(event.locationInWindow, from: nil)
        let route = MenuBarShortcutRouter.route(
            kind: self.shortcutKind(for: event),
            eventIsOnItemWindow: event.window === button.window,
            locationIsInsideItem: button.bounds.contains(location)
        )
        guard route == .presentMenu else {
            return MenuBarShortcutRouter.outsideMouseDown(
                event,
                isPanelShown: self.popover.isShown,
                panel: self.popover.contentViewController?.view.window,
                isOnStatusItem: event.window === button.window && button.bounds.contains(location)
            ) { self.dismiss() }
        }
        self.dismiss()
        NSMenu.popUpContextMenu(self.shortcutMenu, with: event, for: button)
        return nil
    }

    private func handlePanelKeyEvent(_ event: NSEvent) -> NSEvent? {
        let decision = MenuBarShortcutRouter.escapeKeyDecision(
            isPanelShown: self.popover.isShown,
            characters: event.characters,
            modifierFlags: event.modifierFlags,
            windows: MenuBarEscapeWindows(
                event: event.window,
                panel: self.popover.contentViewController?.view.window,
                key: NSApplication.shared.keyWindow
            )
        )
        guard decision == .consume else {
            return event
        }
        if self.model.cancelSubscriptionDrag() {
            return nil
        }
        decision.perform(
            page: self.model.selection.page,
            showOverview: { self.model.showOverview() },
            dismiss: { self.dismiss() }
        )
        return nil
    }

    private func shortcutKind(for event: NSEvent) -> MenuBarShortcutEventKind {
        if event.type == .rightMouseDown {
            return .secondary
        }
        if event.type == .leftMouseDown, event.modifierFlags.contains(.control) {
            return .controlSecondary
        }
        if event.type == .leftMouseDown {
            return .primary
        }
        return .other
    }

    @objc
    func refreshFromShortcutMenu() {
        self.shortcutDispatcher.perform(.refresh)
    }

    @objc
    func settingsFromShortcutMenu() {
        self.shortcutDispatcher.perform(.settings)
    }

    @objc
    func quitFromShortcutMenu() {
        self.shortcutDispatcher.perform(.quit)
    }
}
