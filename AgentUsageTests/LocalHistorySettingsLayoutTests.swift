import SwiftUI
import Testing

@MainActor
struct LocalHistorySettingsLayoutTests {
    @Test
    func sourceSettingsFitNarrowAndNormalWidthsWithoutPresentingAWindow() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let sources: [Data?] = [
            nil,
            try JSONEncoder().encode(
                LocalSourceSelection(bookmark: Data([1]), isEnabled: false)
            ),
            try JSONEncoder().encode(
                LocalSourceSelection(bookmark: Data([1]), isEnabled: true)
            ),
            Data("invalid saved source".utf8),
        ]
        for data in sources {
            context.defaults.set(data, forKey: LocalHistorySource.openCode.preferenceKey)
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
    @Test
    func allSourcesAndStaleStatusesRemainInsideScrollableSettings() async throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let openCode = try SQLiteUsageFixture()
        let codex = try CodexHistoryFixture()
        try FileManager.default.createDirectory(
            at: codex.root.appendingPathComponent("sessions"),
            withIntermediateDirectories: true
        )
        let kimi = try CodexHistoryFixture()
        let state = "{\"id\":\"root\",\"version\":2,\"createdAt\":1000}"
        _ = try kimi.write(Data(state.utf8), path: "sessions/work/root/state.json")
        let header = """
            {"type":"metadata","protocol_version":"1.5","created_at":1000}
            """
        _ = try kimi.write(Data(header.utf8), path: "sessions/work/root/agents/main/wire.jsonl")
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits) { urls, _ in
            try LocalUsageFixtures.storeRead([], roots: urls, issues: [])
        }
        let history = context.coordinator(reader: reader)
        defer {
            for kind in LocalHistorySource.allCases { context.removeSources(history, kind: kind) }
        }
        let choices: [(LocalHistorySource, URL)] = [
            (.openCode, openCode.url), (.codex, codex.root), (.kimiCode, kimi.root),
        ]
        for (kind, url) in choices {
            await history.add(url, kind: kind)?.value
        }
        try FileManager.default.removeItem(at: openCode.url)
        try FileManager.default.removeItem(at: codex.root)
        try FileManager.default.removeItem(at: kimi.root)
        history.refresh()
        try await context.settle(history)
        #expect(history.sourceSummaries.count == 3)
        let allStale = history.sourceSummaries.values.allSatisfy(\.isStale)
        #expect(allStale)
        let root = SettingsView(model: DashboardModel(history: history, quota: nil))
            .dynamicTypeSize(.accessibility3)
        let host = NSHostingController(rootView: root)
        let available = CGSize(width: 500, height: 300)
        let size = host.sizeThatFits(in: available)
        #expect(size.width <= available.width)
        #expect(size.height <= available.height)
        host.view.setFrameSize(size)
        host.view.layoutSubtreeIfNeeded()
        #expect(!self.scrollViews(in: host.view).isEmpty)
        let content = NSHostingController(rootView: LocalHistorySettingsView(history: history))
        #expect(
            content.sizeThatFits(in: CGSize(width: size.width, height: 1_000)).height > size.height
        )
    }

    @Test
    func providerAliasSettingsFitAllStatesWithoutPresentingAWindow() throws {
        let context = try LocalHistoryTestContext()
        defer { context.clean() }
        let reader = LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        let record = try LocalProviderAliasRecord(
            aliases: [
                try LocalProviderAlias(identifier: "private-route", provider: .commandCode)
            ]
        )
        let states: [Data?] = [
            nil,
            try JSONEncoder().encode(record),
            Data("invalid alias settings".utf8),
        ]
        for state in states {
            if let state {
                context.defaults.set(state, forKey: LocalSourcePreferences.providerAliasesKey)
            } else {
                context.defaults.removeObject(forKey: LocalSourcePreferences.providerAliasesKey)
            }
            let history = context.coordinator(reader: reader)
            let root = LocalProviderAliasSettingsView(history: history)
            let controller = NSHostingController(rootView: root)
            for width in [CGFloat(240), PanelLayout.preferredWidth] {
                let size = controller.sizeThatFits(in: CGSize(width: width, height: 900))
                #expect(size.width.isFinite)
                #expect(size.height.isFinite)
                #expect(size.width <= width)
                #expect(size.height > 0)
            }
            #expect(!history.isRefreshing)
        }
    }

    private func scrollViews(in view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { self.scrollViews(in: $0) }
    }
}
