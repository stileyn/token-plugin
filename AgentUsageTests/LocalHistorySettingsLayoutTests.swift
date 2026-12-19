import SwiftUI
import Testing

@MainActor
struct LocalHistorySettingsLayoutTests {
    @Test
    func sourceSettingsFitNarrowAndNormalWidthsWithoutPresentingAWindow() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let preferences = LocalSourcePreferences(defaults: context.defaults)
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        for source in [
            nil,
            LocalSourceSelection(bookmark: Data([1]), isEnabled: false),
            LocalSourceSelection(bookmark: Data([1]), isEnabled: true),
        ] {
            try preferences.save(source, source: .openCode)
            let history = context.coordinator(reader: reader)
            for colorScheme in [ColorScheme.light, .dark] {
                let root = LocalHistorySettingsView(history: history)
                    .environment(\.colorScheme, colorScheme)
                let controller = NSHostingController(rootView: root)
                for width in [CGFloat(240), PanelLayout.preferredWidth] {
                    let size = controller.sizeThatFits(in: CGSize(width: width, height: 1_000))
                    #expect(size.width.isFinite)
                    #expect(size.height.isFinite)
                    #expect(size.width <= width)
                    #expect(size.height > 0)
                }
            }
            #expect(!history.isRefreshing)
        }
    }
}
