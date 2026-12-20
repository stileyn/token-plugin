import SwiftUI
import Testing

@MainActor
struct QuotaSurfaceLayoutTests {
    @Test
    func pendingHeaderRetainsRefreshWithinANarrowFrame() throws {
        let frames = StatisticsTestHarness().frames(
            RotatingHeaderView(
                phrases: SyntheticDashboard.snapshot.headerPhrases,
                isRefreshing: true
            ) {
                Issue.record("Unexpected refresh")
            },
            width: 240,
            height: 100
        )
        let button = try #require(frames["header-refresh-button"])
        let pending = try #require(frames["header-refresh-pending"])
        #expect(!button.isEmpty)
        #expect(!pending.isEmpty)
        #expect(pending.maxX <= button.minX)
        #expect(button.maxX <= 240)
    }

    @Test
    func configuredLimitsRenderInBothScopesWithoutReportsOrAdditionalReads() async throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        let id = try fixture.connect("first")
        fixture.quota.setEnabled(true, id: id)
        try await fixture.gate.wait(for: 1, deadline: fixture.context.deadline)
        await fixture.gate.complete(
            id,
            result: .success(try fixture.reading(id, used: 0.1, plan: nil))
        )
        try await fixture.settle()
        let providers = fixture.quota.providers
        let provider = try #require(providers.first)
        let harness = StatisticsTestHarness()
        let overview = harness.frames(AccountLimitsView(providers: providers, updated: nil))
        let expanded = harness.frames(
            AccountStatisticsBody(
                usage: .empty,
                providers: providers,
                quotaUpdated: nil,
                initiallyExpanded: [provider.id]
            )
        )
        #expect(overview["quota-\(provider.id)-week"] != nil)
        #expect(expanded["quota-only-\(provider.id)"] != nil)
        #expect(expanded["quota-\(provider.id)-week"] != nil)
        #expect(AccountPeriodUsage.empty.confirmedTokens == nil)
        #expect(!AccountPeriodUsage.empty.status.contains("account limits are off"))
        let count = await fixture.gate.calls.count
        #expect(count == 1)
    }

    @Test
    func settingsFitConfiguredDisclosuresWithNativeScrolling() throws {
        let fixture = try QuotaTestFixture()
        defer { fixture.close() }
        for _ in 0..<4 {
            let identity = try QuotaIdentity(
                providerID: "synthetic",
                accountID: UUID().uuidString,
                workspaceID: nil
            )
            let restored = fixture.quota.restore(
                QuotaConnection(
                    id: UUID(),
                    name: "Synthetic provider",
                    disclosure: String(repeating: "Synthetic network disclosure. ", count: 10),
                    fallback: "Provider usage",
                    expectedIdentity: identity,
                    verifiedIdentity: identity,
                    clientBinding: nil
                )
            )
            #expect(restored)
        }
        let history = fixture.context.coordinator(
            reader: LocalHistoryReader(limits: SQLiteUsageFixture.limits)
        )
        let model = DashboardModel(history: history, quota: fixture.quota)
        let host = NSHostingController(rootView: SettingsView(model: model))
        let available = CGSize(width: 340, height: 300)
        let size = host.sizeThatFits(in: available)
        #expect(size.width <= available.width)
        #expect(size.height <= available.height)
        host.view.setFrameSize(size)
        host.view.layoutSubtreeIfNeeded()
        #expect(self.hasScrollView(host.view))
        let content = NSHostingController(rootView: QuotaSettingsView(quota: fixture.quota))
        #expect(
            content.sizeThatFits(in: CGSize(width: available.width, height: 1_000)).height
                > size.height
        )
        #expect(host.view.window == nil)
    }

    private func hasScrollView(_ view: NSView) -> Bool {
        view is NSScrollView || view.subviews.contains { self.hasScrollView($0) }
    }
}
