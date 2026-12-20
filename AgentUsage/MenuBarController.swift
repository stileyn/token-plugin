import AppKit
import SwiftUI

private enum MenuBarMetrics {
    static let nativePopoverChromeAllowance: CGFloat = 24
}

final class StatusPopover: NSPopover {
    var onCancel: (() -> Void)?

    override func cancelOperation(_: Any?) {
        self.onCancel?()
    }
}

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    let model: DashboardModel
    private let settings: SettingsWindowController
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = StatusPopover()
    private var hostingController: NSHostingController<DashboardView>?
    private var presentationLifecycle = MenuBarPresentationLifecycle()
    private let outsideMouseMonitor = PopoverMouseMonitor()
    nonisolated(unsafe) var shortcutEventMonitor: Any?
    nonisolated(unsafe) private var wakeObserver: (any NSObjectProtocol)?
    lazy var shortcutMenu = MenuBarShortcutMenu.make(
        target: self,
        refreshAction: #selector(self.refreshFromShortcutMenu),
        settingsAction: #selector(self.settingsFromShortcutMenu),
        quitAction: #selector(self.quitFromShortcutMenu)
    )
    lazy var shortcutDispatcher = MenuBarShortcutDispatcher(
        refresh: { [weak self] in self?.model.refresh() },
        settings: { [weak self] in self?.settings.show() },
        quit: { NSApplication.shared.terminate(nil) }
    )

    init(model: DashboardModel, settings: SettingsWindowController) {
        self.model = model
        self.settings = settings
        super.init()
        self.configureStatusItem()
        self.configurePopover()
        self.installShortcutMenuMonitor()
        self.wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak model] _ in
            Task { @MainActor in model?.didWake() }
        }
        #if DEBUG
            OpeningProbe.shared.start()
        #endif
    }

    @objc
    private func togglePopover() {
        if self.popover.isShown {
            self.dismiss()
        } else {
            self.present()
        }
    }

    func present() {
        self.present(cancelExpandedSession: nil)
    }

    func present(cancelExpandedSession: (() -> Void)?) {
        self.outsideMouseMonitor.stop()
        self.model.resetNavigation()
        self.model.panelClosed()
        self.presentationLifecycle.present(
            prepare: {
                #if DEBUG
                    PeriodControlReadiness.shared.activationStarted()
                    let today = self.model.snapshot.periods.today
                    OpeningProbe.shared.activationStarted(
                        refreshPending: self.model.isRefreshing,
                        expectedTodayTokens: today.tokensAvailable ? today.tokens : nil
                    )
                #endif
                guard let button = self.statusItem.button,
                    self.isAnchorVisible(button),
                    self.updatePopoverSize()
                else {
                    return false
                }
                NSApplication.shared.activate()
                return true
            },
            show: {
                guard let button = self.statusItem.button, self.isAnchorVisible(button) else {
                    return false
                }
                self.popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                return self.popover.isShown
            },
            cancelSession: {
                cancelExpandedSession?()
            },
            endProbe: {
                #if DEBUG
                    OpeningProbe.shared.presentationFailed()
                #endif
            },
            presentationStarted: {
                self.model.panelOpened()
                self.outsideMouseMonitor.start { [weak self] in
                    self?.dismiss()
                }
                #if DEBUG
                    OpeningProbe.shared.presentationStarted(
                        window: self.popover.contentViewController?.view.window,
                        hostView: self.popover.contentViewController?.view
                    )
                #endif
            }
        )
    }

    private func isAnchorVisible(_ button: NSStatusBarButton) -> Bool {
        guard self.statusItem.isVisible,
            !button.isHiddenOrHasHiddenAncestor,
            let window = button.window
        else {
            return false
        }
        return window.isVisible
    }

    private func configureStatusItem() {
        guard let button = self.statusItem.button else {
            return
        }
        button.image = NSImage(named: NSImage.Name("MenuBarRobot"))
        button.image?.isTemplate = true
        button.toolTip = "Agent Usage"
        button.setAccessibilityLabel("Agent Usage")
        if #available(macOS 27.0, *) {
            self.statusItem.expandedInterfaceDelegate = self
        } else {
            button.target = self
            button.action = #selector(self.togglePopover)
        }
    }

    private func configurePopover() {
        self.popover.behavior = .transient
        self.popover.animates = false
        self.popover.delegate = self
        self.popover.onCancel = { [weak self] in
            guard let self else {
                return
            }
            MenuBarShortcutRouter.cancelPanel(
                model: self.model,
                dragButtonPressed: NSEvent.pressedMouseButtons & 1 != 0,
                showOverview: { self.model.showOverview() },
                dismiss: { self.dismiss() }
            )
        }
        let controller = NSHostingController(
            rootView: DashboardView(
                model: self.model,
                onDismiss: { [weak self] in
                    self?.dismiss()
                },
                onDisplayChange: { [weak self] in
                    self?.updatePopoverSizeIfVisible()
                },
                onOpenSettings: { [weak self] in
                    self?.settings.show()
                },
                onOpenSubscriptions: { [weak self] in
                    self?.settings.showSubscriptions()
                }
            )
        )
        self.hostingController = controller
        self.popover.contentViewController = controller
    }

    private func availableContentSize() -> CGSize? {
        guard let button = self.statusItem.button,
            let window = button.window,
            let screen = window.screen
        else {
            return nil
        }
        return PanelLayout.availableSize(
            anchorFrame: window.convertToScreen(button.convert(button.bounds, to: nil)),
            visibleFrame: screen.visibleFrame,
            preferredWidth: PanelLayout.preferredWidth,
            chromeHeight: MenuBarMetrics.nativePopoverChromeAllowance
        )
    }

    private func updatePopoverSizeIfVisible() {
        guard self.popover.isShown else {
            return
        }
        if !self.updatePopoverSize() {
            self.closePopover()
        }
    }

    @discardableResult
    private func updatePopoverSize() -> Bool {
        guard let hostingController = self.hostingController,
            let available = self.availableContentSize()
        else {
            return false
        }
        let fitting = hostingController.sizeThatFits(in: available)
        let size = NSSize(
            width: min(fitting.width, available.width),
            height: PanelLayout.height(
                contentHeight: fitting.height,
                availableHeight: available.height
            )
        )
        guard size.width > 0, size.height > 0 else {
            return false
        }
        self.popover.contentSize = size
        return true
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
    deinit {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let monitor = self.shortcutEventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
