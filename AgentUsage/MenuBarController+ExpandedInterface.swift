import AppKit

@available(macOS 27.0, *)
extension MenuBarController: @preconcurrency NSStatusItemExpandedInterfaceDelegate {
    func statusItem(
        _: NSStatusItem,
        didBegin session: NSStatusItemExpandedInterfaceSession
    ) {
        self.present {
            session.cancel()
        }
    }

    func statusItemDidEndExpandedInterfaceSession(_: NSStatusItem, animated _: Bool) {
        self.closePopover()
    }
}
