import Testing

@MainActor
struct StatisticsQuotaSemanticsTests {
    private let harness = StatisticsTestHarness()

    private func assertQuotaFrames(snapshot: DashboardSnapshot) throws {
        let overviewFrames = self.harness.frames(
            AccountLimitsView(
                providers: snapshot.providers,
                updated: snapshot.accountUpdated
            )
        )
        let expandedFrames = self.harness.frames(
            AccountStatisticsBody(
                usage: snapshot.accountPeriods.today,
                providers: snapshot.providers,
                quotaUpdated: snapshot.accountUpdated,
                initiallyExpanded: ["command-code", "opencode-go"]
            )
        )
        #expect(overviewFrames["overview-limits-updated"] != nil)
        #expect(expandedFrames["expanded-limits-updated"] != nil)
        let command = try #require(snapshot.providers.first { $0.id == "command-code" })
        for window in command.windows {
            let id = "quota-command-code-\(window.id)"
            #expect(overviewFrames[id] != nil)
            #expect(expandedFrames[id] != nil)
        }
        let openCode = try #require(snapshot.providers.first { $0.id == "opencode-go" })
        for window in openCode.windows {
            let id = "quota-opencode-go-\(window.id)"
            #expect(overviewFrames[id] != nil)
            #expect(expandedFrames[id] != nil)
        }
    }

    @Test
    func quotaFramesMatchAcrossOverviewAndExpandedReports() throws {
        for snapshot in [
            SyntheticDashboard.snapshot,
            SyntheticDashboard.monthlyOnly,
            SyntheticDashboard.firstUse,
            SyntheticDashboard.unavailable,
        ] {
            try self.assertQuotaFrames(snapshot: snapshot)
        }
    }

    @Test
    func quotaLabelsDistinguishStandardFirstUseAndUnavailableWindows() throws {
        let firstUse = try #require(
            SyntheticDashboard.firstUse.providers.first { $0.id == "command-code" }
        )
        #expect(firstUse.windows[0].accessibilityDescription.contains("5h from first request"))
        #expect(firstUse.windows[1].accessibilityDescription.contains("7d from first request"))
        let monthlyOnly = try #require(
            SyntheticDashboard.monthlyOnly.providers.first { $0.id == "command-code" }
        )
        #expect(monthlyOnly.windows[0].accessibilityDescription.contains("reset unavailable"))
        #expect(monthlyOnly.windows[1].accessibilityDescription.contains("reset unavailable"))
        #expect(monthlyOnly.windows[2].accessibilityDescription.contains("12d 8h"))
        let unavailable = try #require(
            SyntheticDashboard.unavailable.providers.first { $0.id == "opencode-go" }
        )
        #expect(unavailable.windows[0].accessibilityDescription.contains("usage unavailable"))
        #expect(unavailable.windows[0].accessibilityDescription.contains("no meter"))
        #expect(
            unavailable.windows[0].accessibilityDescription.contains("Reset time unavailable")
        )
    }

    @Test
    func collapsedAndExpandedDisclosuresKeepOtherCardsVisible() {
        let snapshot = SyntheticDashboard.snapshot
        let collapsed = self.harness.frames(
            AccountStatisticsBody(
                usage: snapshot.accountPeriods.today,
                providers: snapshot.providers,
                quotaUpdated: snapshot.accountUpdated
            )
        )
        #expect(collapsed["limits-command-code"] != nil)
        #expect(collapsed["quota-command-code-command-session"] == nil)
        #expect(collapsed["account-report-opencode-go"] != nil)
        #expect(collapsed["account-report-codex"] != nil)

        let expanded = self.harness.frames(
            AccountStatisticsBody(
                usage: snapshot.accountPeriods.today,
                providers: snapshot.providers,
                quotaUpdated: snapshot.accountUpdated,
                initiallyExpanded: ["command-code"]
            )
        )
        #expect(expanded["quota-command-code-command-session"] != nil)
        #expect(expanded["quota-command-code-command-weekly"] != nil)
        #expect(expanded["quota-command-code-command-monthly"] != nil)
        #expect(expanded["account-report-opencode-go"] != nil)
        #expect(expanded["account-report-codex"] != nil)
    }

    @Test
    func emptyWindowProviderSuppressesItsDisclosure() {
        let snapshot = SyntheticDashboard.snapshot
        let emptyWindowProviders = snapshot.providers.map { provider in
            provider.id == "kimi"
                ? ProviderUsage(
                    id: provider.id,
                    name: provider.name,
                    plan: provider.plan,
                    status: nil,
                    checksEnabled: true,
                    windows: []
                )
                : provider
        }
        let frames = self.harness.frames(
            AccountStatisticsBody(
                usage: snapshot.accountPeriods.today,
                providers: emptyWindowProviders,
                quotaUpdated: snapshot.accountUpdated,
                initiallyExpanded: ["kimi"]
            )
        )
        #expect(frames["account-report-kimi"] != nil)
        #expect(frames["limits-kimi"] == nil)
        #expect(frames["quota-kimi-kimi-monthly"] == nil)
    }

    @Test
    func reportRetrievalTimeStaysSeparateFromLimitsUpdateTime() throws {
        let snapshot = SyntheticDashboard.snapshot
        let cached = try #require(
            snapshot.accountPeriods.today.providers.first { $0.id == "codex" }
        )
        #expect(snapshot.accountUpdated == "10:35")
        #expect(cached.updated.contains("Retrieved 10:29"))
        #expect(snapshot.accountUpdated != "10:29")
    }

    @Test
    func resetFixturesPreserveAccountReports() {
        let standard = SyntheticDashboard.snapshot
        for fixture in [
            SyntheticDashboard.monthlyOnly,
            SyntheticDashboard.firstUse,
            SyntheticDashboard.unavailable,
        ] {
            #expect(fixture.accountPeriods == standard.accountPeriods)
            #expect(fixture.accountUpdated == standard.accountUpdated)
        }
    }
}
