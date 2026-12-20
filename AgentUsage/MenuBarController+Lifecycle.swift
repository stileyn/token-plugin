import AppKit

@MainActor
extension MenuBarController {
    func quit() {
        guard !self.isQuitting else {
            return
        }
        self.isQuitting = true
        QuitLifecycle(
            cancelOwnedWork: { [weak self] in
                self?.model.shutdown()
                self?.settings.closeForQuit()
            },
            removeRobot: { [weak self] in
                self?.removeOwnedInterface()
            },
            terminate: self.terminate
        ).perform()
    }

    private func removeOwnedInterface() {
        self.popover.onCancel = nil
        self.outsideMouseMonitor.stop()
        if self.popover.isShown {
            self.popover.close()
        }
        if let wakeObserver = self.wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let monitor = self.shortcutEventMonitor {
            NSEvent.removeMonitor(monitor)
            self.shortcutEventMonitor = nil
        }
        NSStatusBar.system.removeStatusItem(self.statusItem)
    }

    func dismiss() {
        if self.popover.isShown {
            self.closePopover()
        } else {
            self.outsideMouseMonitor.stop()
            if #available(macOS 27.0, *) {
                self.statusItem.expandedInterfaceSession?.cancel()
            }
        }
    }

    func closePopover() {
        self.model.panelClosed()
        self.outsideMouseMonitor.stop()
        if self.popover.isShown {
            self.popover.close()
        }
    }

    func popoverDidClose(_: Notification) {
        guard !self.popover.isShown else {
            return
        }
        self.outsideMouseMonitor.stop()
        self.model.panelClosed()
        self.model.resetNavigation()
        #if DEBUG
            OpeningProbe.shared.dismissed()
        #endif
        if #available(macOS 27.0, *) {
            self.statusItem.expandedInterfaceSession?.cancel()
        }
    }
}
