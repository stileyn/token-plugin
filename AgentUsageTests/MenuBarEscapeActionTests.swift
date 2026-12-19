import AppKit
import Testing

@MainActor
struct MenuBarEscapeActionTests {
    @Test
    func focusedEscapeRoutesEachPageExactlyOnce() {
        let window = NSWindow(
            contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false
        )
        let decision = MenuBarShortcutRouter.escapeKeyDecision(
            isPanelShown: true,
            characters: "\u{1b}",
            modifierFlags: [],
            windows: MenuBarEscapeWindows(event: window, panel: window, key: window)
        )
        #expect(decision == .consume)
        var overviewCount = 0
        var dismissCount = 0
        decision.perform(
            page: .statistics,
            showOverview: { overviewCount += 1 },
            dismiss: { dismissCount += 1 }
        )
        #expect(overviewCount == 1)
        #expect(dismissCount == 0)
        decision.perform(
            page: .overview,
            showOverview: { overviewCount += 1 },
            dismiss: { dismissCount += 1 }
        )
        #expect(overviewCount == 1)
        #expect(dismissCount == 1)
        MenuBarShortcutKeyDecision.passThrough.perform(
            page: .overview,
            showOverview: { overviewCount += 1 },
            dismiss: { dismissCount += 1 }
        )
        #expect(overviewCount == 1)
        #expect(dismissCount == 1)
    }
}
