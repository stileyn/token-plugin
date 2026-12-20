import AppKit
import Testing

@MainActor
struct MenuBarEscapeActionTests {
    @Test
    func focusedEscapeProducesConsumeDecision() {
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
        #expect(MenuBarShortcutKeyDecision.passThrough != .consume)
    }

    @Test
    func cancelOperationAndEscapePathConsumeOnlyAnActiveDrag() {
        let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        var overviewCount = 0
        var dismissCount = 0
        model.beginSubscriptionDrag()
        MenuBarShortcutRouter.cancelPanel(
            model: model,
            dragButtonPressed: true,
            showOverview: { overviewCount += 1 },
            dismiss: { dismissCount += 1 }
        )
        #expect(overviewCount == 0)
        #expect(dismissCount == 0)
        #expect(!model.cancelSubscriptionDrag())
        MenuBarShortcutRouter.cancelPanel(
            model: model,
            dragButtonPressed: true,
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
            dragButtonPressed: true,
            showOverview: { statistics.showOverview() },
            dismiss: { Issue.record("Unexpected dismiss") }
        )
        #expect(statistics.selection.page == .statistics)
        MenuBarShortcutRouter.cancelPanel(
            model: statistics,
            dragButtonPressed: true,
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
            dragButtonPressed: true,
            showOverview: { Issue.record("Unexpected overview") },
            dismiss: { dismissCount += 1 }
        )
        #expect(dismissCount == 1)
    }

    @Test
    func outsideReleaseThenEscapeRetiresDragAndRunsOrdinaryEscape() {
        let model = DashboardModel(snapshot: SyntheticDashboard.snapshot)
        var dismissCount = 0
        let generation = model.subscriptionDragGeneration
        model.beginSubscriptionDrag()
        var state = SubscriptionDropState()
        _ = state.begin(sourceID: "a", visibleIDs: ["a", "b"], marker: UUID())
        _ = state.preview(
            locationY: 5,
            visibleIDs: ["a", "b"],
            frames: [
                "a": CGRect(x: 0, y: 0, width: 100, height: 90),
                "b": CGRect(x: 0, y: 100, width: 100, height: 90),
            ]
        )
        state.exited()
        #expect(state.isDragging)
        MenuBarShortcutRouter.cancelPanel(
            model: model,
            dragButtonPressed: false,
            showOverview: { Issue.record("Unexpected overview") },
            dismiss: { dismissCount += 1 }
        )
        #expect(dismissCount == 1)
        #expect(model.subscriptionDragGeneration == generation + 1)
        #expect(!model.cancelSubscriptionDrag(dragButtonPressed: false))

        model.beginSubscriptionDrag()
        MenuBarShortcutRouter.cancelPanel(
            model: model,
            dragButtonPressed: true,
            showOverview: { Issue.record("Unexpected overview") },
            dismiss: { dismissCount += 1 }
        )
        #expect(dismissCount == 1)
        #expect(!model.cancelSubscriptionDrag(dragButtonPressed: false))
        MenuBarShortcutRouter.cancelPanel(
            model: model,
            dragButtonPressed: false,
            showOverview: { Issue.record("Unexpected overview") },
            dismiss: { dismissCount += 1 }
        )
        #expect(dismissCount == 2)
    }
}
