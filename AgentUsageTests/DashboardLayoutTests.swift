import SwiftUI
import Testing

@MainActor
struct DashboardLayoutTests {
    private func snapshot(rowCount: Int) -> DashboardSnapshot {
        let rows = (0..<rowCount).map { index in
            ModelUsage(
                id: "model-\(index)",
                name: "Model \(index)",
                route: "Synthetic",
                requests: 1,
                tokens: 120
            )
        }
        let usage = PeriodUsage(
            requests: rowCount,
            tokens: rowCount * 120,
            dateRange: "Synthetic",
            rows: rows
        )
        return DashboardSnapshot(
            providers: SyntheticDashboard.snapshot.providers,
            periods: PeriodSnapshots(
                today: usage,
                sevenDays: usage,
                thirtyDays: usage,
                allTime: usage
            ),
            headerPhrases: SyntheticDashboard.snapshot.headerPhrases,
            accountUpdated: "10:30"
        )
    }

    private func size(
        snapshot: DashboardSnapshot,
        width: CGFloat,
        height: CGFloat,
        sizeCategory: ContentSizeCategory
    ) -> CGSize {
        let model = DashboardModel(snapshot: snapshot)
        let view = DashboardView(
            model: model,
            onDismiss: { fatalError("Unused") },
            onDisplayChange: { fatalError("Unused") },
            onOpenSettings: { fatalError("Unused") },
            onOpenSubscriptions: { fatalError("Unused") }
        )
        .environment(\.sizeCategory, sizeCategory)
        let controller = NSHostingController(rootView: AnyView(view))
        return controller.sizeThatFits(in: CGSize(width: width, height: height))
    }

    @Test
    func contentHeightIsDerivedFromTheFixture() {
        let size = self.size(
            snapshot: self.snapshot(rowCount: 2),
            width: 380,
            height: 2_000,
            sizeCategory: .large
        )

        #expect(size.height > 0)
        #expect(size.height < 2_000)
    }

    @Test
    func exactFitAndOnePointShortfallUseTheProposal() {
        let snapshot = self.snapshot(rowCount: 2)
        let natural = self.size(
            snapshot: snapshot,
            width: 380,
            height: 2_000,
            sizeCategory: .large
        ).height
        let exact = self.size(
            snapshot: snapshot,
            width: 380,
            height: natural,
            sizeCategory: .large
        )
        let short = self.size(
            snapshot: snapshot,
            width: 380,
            height: natural - 1,
            sizeCategory: .large
        )

        #expect(exact.height <= natural)
        #expect(short.height <= natural - 1)
    }

    @Test
    func narrowAndShortAreasBoundThePanel() {
        let size = self.size(
            snapshot: self.snapshot(rowCount: 2),
            width: 300,
            height: 400,
            sizeCategory: .large
        )

        #expect(size.width <= 300)
        #expect(size.height <= 400)
    }

    @Test
    func moreRowsAndLargeTextRemainBounded() {
        let size = self.size(
            snapshot: self.snapshot(rowCount: 20),
            width: 380,
            height: 400,
            sizeCategory: .accessibilityExtraExtraExtraLarge
        )

        #expect(size.height <= 400)
    }

    @Test
    func screenOriginDoesNotChangeAvailableHeight() {
        let chrome: CGFloat = 24
        let first = PanelLayout.availableHeight(
            anchorFrame: CGRect(x: 800, y: 700, width: 20, height: 20),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_200, height: 900),
            chromeHeight: chrome
        )
        let second = PanelLayout.availableHeight(
            anchorFrame: CGRect(x: 2_800, y: 300, width: 20, height: 20),
            visibleFrame: CGRect(x: 2_000, y: -400, width: 1_200, height: 900),
            chromeHeight: chrome
        )

        #expect(first == second)
        #expect(PanelLayout.height(contentHeight: 500, availableHeight: 500) == 500)
        #expect(PanelLayout.height(contentHeight: 500, availableHeight: 499) == 499)
    }

    @Test
    func anchorsOutsideTheVisibleRangeCannotExceedIt() {
        let visible = CGRect(x: 0, y: 0, width: 1_200, height: 700)
        let above = CGRect(x: 800, y: 740, width: 20, height: 20)
        let below = CGRect(x: 800, y: -20, width: 20, height: 20)

        #expect(
            PanelLayout.availableHeight(
                anchorFrame: above,
                visibleFrame: visible,
                chromeHeight: 24
            ) == 676
        )
        #expect(
            PanelLayout.availableHeight(
                anchorFrame: below,
                visibleFrame: visible,
                chromeHeight: 24
            ) == 0
        )
        #expect(
            PanelLayout.availableSize(
                anchorFrame: above,
                visibleFrame: visible,
                preferredWidth: 380,
                chromeHeight: 24
            ) == CGSize(width: 380, height: 676)
        )
        #expect(
            PanelLayout.availableSize(
                anchorFrame: below,
                visibleFrame: visible,
                preferredWidth: 380,
                chromeHeight: 24
            ) == nil
        )
    }

    @Test
    func missingDisplayDataHasNoPresentationSize() {
        let anchor = CGRect(x: 800, y: 700, width: 20, height: 20)
        let visible = CGRect(x: 0, y: 0, width: 1_200, height: 900)

        #expect(
            PanelLayout.availableSize(
                anchorFrame: nil,
                visibleFrame: visible,
                preferredWidth: 380,
                chromeHeight: 24
            ) == nil
        )
        #expect(
            PanelLayout.availableSize(
                anchorFrame: anchor,
                visibleFrame: nil,
                preferredWidth: 380,
                chromeHeight: 24
            ) == nil
        )
        #expect(
            PanelLayout.availableSize(
                anchorFrame: .zero,
                visibleFrame: visible,
                preferredWidth: 380,
                chromeHeight: 24
            ) == nil
        )
        #expect(
            PanelLayout.availableSize(
                anchorFrame: anchor,
                visibleFrame: .zero,
                preferredWidth: 380,
                chromeHeight: 24
            ) == nil
        )
    }
}
