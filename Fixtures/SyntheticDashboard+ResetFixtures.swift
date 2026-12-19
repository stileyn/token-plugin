import Foundation

#if DEBUG
    extension SyntheticDashboard {
        static let monthlyOnly = replacingCommandWindows([
            QuotaWindow(
                id: "command-session",
                name: "Session (5h)",
                usedPercent: 0,
                resetText: "5h · reset unavailable",
                resetAccessibility: "Reset time unavailable",
                isBlocked: false,
                status: .current
            ),
            QuotaWindow(
                id: "command-weekly",
                name: "Weekly",
                usedPercent: 0,
                resetText: "7d · reset unavailable",
                resetAccessibility: "Reset time unavailable",
                isBlocked: false,
                status: .current
            ),
            QuotaWindow(
                id: "command-monthly",
                name: "Monthly",
                usedPercent: 25,
                resetText: "12d 8h",
                resetAccessibility: "January 24, 2026 at 18:30",
                isBlocked: false,
                status: .current
            ),
        ])

        static let firstUse = replacingCommandWindows([
            QuotaWindow(
                id: "command-session",
                name: "Session (5h)",
                usedPercent: 0,
                resetText: "5h from first request",
                resetAccessibility: "Provider confirmed the window has not started",
                isBlocked: false,
                status: .current
            ),
            QuotaWindow(
                id: "command-weekly",
                name: "Weekly",
                usedPercent: 0,
                resetText: "7d from first request",
                resetAccessibility: "Provider confirmed the window has not started",
                isBlocked: false,
                status: .current
            ),
            QuotaWindow(
                id: "command-monthly",
                name: "Monthly",
                usedPercent: 25,
                resetText: "12d 8h",
                resetAccessibility: "January 24, 2026 at 18:30",
                isBlocked: false,
                status: .current
            ),
        ])

        static let unavailable = DashboardSnapshot(
            providers: snapshot.providers.map { provider in
                if provider.id == "opencode-go" {
                    ProviderUsage(
                        id: provider.id,
                        name: provider.name,
                        plan: provider.plan,
                        status: nil,
                        checksEnabled: true,
                        windows: [
                            QuotaWindow(
                                id: "opencode-session",
                                name: "Session",
                                usedPercent: nil,
                                resetText: "Reset time unavailable",
                                resetAccessibility: "Reset time unavailable",
                                isBlocked: false,
                                status: .current
                            )
                        ]
                    )
                } else {
                    provider
                }
            },
            periods: snapshot.periods,
            headerPhrases: snapshot.headerPhrases,
            accountUpdated: snapshot.accountUpdated,
            accountPeriods: snapshot.accountPeriods
        )

        static var current: DashboardSnapshot {
            switch ProcessInfo.processInfo.environment["AGENT_USAGE_FIXTURE"] {
            case "monthly-only":
                monthlyOnly

            case "first-use":
                firstUse

            case "unavailable":
                unavailable

            default:
                snapshot
            }
        }

        private static func replacingCommandWindows(_ windows: [QuotaWindow]) -> DashboardSnapshot {
            DashboardSnapshot(
                providers: snapshot.providers.map { provider in
                    if provider.id == "command-code" {
                        ProviderUsage(
                            id: provider.id,
                            name: provider.name,
                            plan: provider.plan,
                            status: nil,
                            checksEnabled: true,
                            windows: windows
                        )
                    } else {
                        provider
                    }
                },
                periods: snapshot.periods,
                headerPhrases: snapshot.headerPhrases,
                accountUpdated: snapshot.accountUpdated,
                accountPeriods: snapshot.accountPeriods
            )
        }
    }
#endif
