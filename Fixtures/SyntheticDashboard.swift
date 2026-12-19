#if DEBUG
    enum SyntheticDashboard {
        static let snapshot = DashboardSnapshot(
            providers: [
                ProviderUsage(
                    id: "codex",
                    name: "Codex",
                    plan: nil,
                    status: nil,
                    checksEnabled: true,
                    windows: [
                        QuotaWindow(
                            id: "codex-weekly",
                            name: "Weekly",
                            usedPercent: 30,
                            resetText: "4d 2h",
                            resetAccessibility: "January 16, 2026 at 12:30",
                            isBlocked: false,
                            status: .current
                        )
                    ]
                ),
                ProviderUsage(
                    id: "opencode-go",
                    name: "OpenCode",
                    plan: "Go",
                    status: nil,
                    checksEnabled: true,
                    windows: [
                        QuotaWindow(
                            id: "opencode-session",
                            name: "Session",
                            usedPercent: 50,
                            resetText: "45m",
                            resetAccessibility: "January 12, 2026 at 11:15",
                            isBlocked: false,
                            status: .current
                        )
                    ]
                ),
                ProviderUsage(
                    id: "kimi",
                    name: "Kimi Code",
                    plan: nil,
                    status: nil,
                    checksEnabled: true,
                    windows: [
                        QuotaWindow(
                            id: "kimi-monthly",
                            name: "Monthly",
                            usedPercent: 0,
                            resetText: "18d 3h",
                            resetAccessibility: "January 30, 2026 at 13:30",
                            isBlocked: false,
                            status: .current
                        )
                    ]
                ),
                ProviderUsage(
                    id: "command-code",
                    name: "Command Code",
                    plan: "GOAT",
                    status: nil,
                    checksEnabled: true,
                    windows: [
                        QuotaWindow(
                            id: "command-session",
                            name: "Session (5h)",
                            usedPercent: 20,
                            resetText: "2h 30m",
                            resetAccessibility: "January 12, 2026 at 13:00",
                            isBlocked: false,
                            status: .current
                        ),
                        QuotaWindow(
                            id: "command-weekly",
                            name: "Weekly",
                            usedPercent: 40,
                            resetText: "3d 6h",
                            resetAccessibility: "January 15, 2026 at 16:30",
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
                    ]
                ),
            ],
            periods: PeriodSnapshots(
                today: PeriodUsage(
                    requests: 3,
                    tokens: 240,
                    dateRange: "Jan 12, 2026",
                    rows: [
                        ModelUsage(
                            id: "model-a-command",
                            name: "Model A",
                            route: "Command Code via OpenCode",
                            requests: 2,
                            tokens: 150
                        ),
                        Self.modelB(requests: 1, tokens: 90),
                    ],
                    providers: Self.localProviders(
                        commandRequests: 2,
                        commandTokens: 150,
                        codexRequests: 1,
                        codexTokens: 90
                    )
                ),
                sevenDays: PeriodUsage(
                    requests: 7,
                    tokens: 720,
                    dateRange: "Jan 6 – Jan 12, 2026",
                    rows: [
                        ModelUsage(
                            id: "model-a-command",
                            name: "Model A",
                            route: "Command Code via OpenCode",
                            requests: 6,
                            tokens: 630
                        ),
                        Self.modelB(requests: 1, tokens: 90),
                    ],
                    providers: Self.localProviders(
                        commandRequests: 6,
                        commandTokens: 630,
                        codexRequests: 1,
                        codexTokens: 90
                    )
                ),
                thirtyDays: PeriodUsage(
                    requests: 10,
                    tokens: 980,
                    dateRange: "Dec 14, 2025 – Jan 12, 2026",
                    rows: [
                        ModelUsage(
                            id: "model-a-command",
                            name: "Model A",
                            route: "Command Code via OpenCode",
                            requests: 8,
                            tokens: 800
                        ),
                        Self.modelB(requests: 2, tokens: 180),
                    ],
                    providers: Self.localProviders(
                        commandRequests: 8,
                        commandTokens: 800,
                        codexRequests: 2,
                        codexTokens: 180
                    )
                ),
                allTime: PeriodUsage(
                    requests: 12,
                    tokens: 1_200,
                    dateRange: "Dec 1, 2025 – Jan 12, 2026",
                    rows: [
                        ModelUsage(
                            id: "model-a-command",
                            name: "Model A",
                            route: "Command Code via OpenCode",
                            requests: 9,
                            tokens: 960
                        ),
                        Self.modelB(requests: 3, tokens: 240),
                    ],
                    providers: Self.localProviders(
                        commandRequests: 9,
                        commandTokens: 960,
                        codexRequests: 3,
                        codexTokens: 240
                    )
                )
            ),
            headerPhrases: [
                HeaderPhrase(id: "seven-day-tokens", text: "720 tokens in 7 days"),
                HeaderPhrase(id: "today-tokens", text: "240 tokens today"),
                HeaderPhrase(id: "top-model", text: "Mostly Model A"),
                HeaderPhrase(id: "busiest-weekday", text: "Busiest on Sunday"),
                HeaderPhrase(id: "today-prompts", text: "2 prompts today"),
                HeaderPhrase(id: "today-sessions", text: "3 sessions today"),
            ],
            accountUpdated: "10:35",
            accountPeriods: SyntheticAccountStatistics.snapshots
        )

        private static func modelB(requests: Int, tokens: Int) -> ModelUsage {
            ModelUsage(
                id: "model-b-codex",
                name: "Model B",
                route: "Codex",
                requests: requests,
                tokens: tokens
            )
        }

        private static func localProviders(
            commandRequests: Int,
            commandTokens: Int,
            codexRequests: Int,
            codexTokens: Int
        ) -> [ProviderPeriodUsage] {
            [
                ProviderPeriodUsage(
                    id: "provider-command-code",
                    name: "Command Code",
                    source: "Local",
                    requests: commandRequests,
                    tokens: commandTokens
                ),
                ProviderPeriodUsage(
                    id: "provider-codex",
                    name: "Codex",
                    source: "Local",
                    requests: codexRequests,
                    tokens: codexTokens
                ),
            ]
        }
    }
#endif
