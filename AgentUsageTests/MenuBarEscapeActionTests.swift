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

    @Test
    func cancelOperationAndEscapePathConsumeOnlyAnActiveDrag() {
        let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        var overviewCount = 0
        var dismissCount = 0
        model.beginSubscriptionDrag()
        MenuBarShortcutRouter.cancelPanel(
            model: model,
            showOverview: { overviewCount += 1 },
            dismiss: { dismissCount += 1 }
        )
        #expect(overviewCount == 0)
        #expect(dismissCount == 0)
        #expect(!model.cancelSubscriptionDrag())
        MenuBarShortcutRouter.cancelPanel(
            model: model,
            showOverview: { overviewCount += 1 },
            dismiss: { dismissCount += 1 }
        )
        #expect(overviewCount == 0)
        #expect(dismissCount == 1)

        let statistics = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        statistics.openStatistics(for: .today, overviewScrollOffset: 0, invokingAnchorY: 0.5)
        statistics.beginSubscriptionDrag()
        MenuBarShortcutRouter.cancelPanel(
            model: statistics,
            showOverview: { statistics.showOverview() },
            dismiss: { Issue.record("Unexpected dismiss") }
        )
        #expect(statistics.selection.page == .statistics)
        MenuBarShortcutRouter.cancelPanel(
            model: statistics,
            showOverview: { statistics.showOverview() },
            dismiss: { Issue.record("Unexpected dismiss") }
        )
        #expect(statistics.selection.page == .overview)
    }

    @Test
    func dismissalRetiresActiveDragSoNextCancelIsNotConsumed() {
        let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        var dismissCount = 0
        let generation = model.subscriptionDragGeneration
        model.beginSubscriptionDrag()
        model.panelClosed()
        #expect(model.subscriptionDragGeneration == generation + 1)
        MenuBarShortcutRouter.cancelPanel(
            model: model,
            showOverview: { Issue.record("Unexpected overview") },
            dismiss: { dismissCount += 1 }
        )
        #expect(dismissCount == 1)
    }
}
