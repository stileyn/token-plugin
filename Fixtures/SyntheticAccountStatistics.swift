#if DEBUG
    enum SyntheticAccountStatistics {
        private struct OpenCodePeriod {
            let tokens: Int
            let cost: String?
        }

        static let snapshots = AccountPeriodSnapshots(
            today: Self.period(
                dateRange: "Jan 12, 2026",
                coveredRange: "Jan 12",
                openCode: OpenCodePeriod(tokens: 600, cost: "$0.12"),
                codexTokens: 400,
                requests: 5
            ),
            sevenDays: Self.period(
                dateRange: "Jan 6 – Jan 12, 2026",
                coveredRange: "Jan 6 – Jan 12, 2026",
                openCode: OpenCodePeriod(tokens: 1_800, cost: "$0.84"),
                codexTokens: 1_300,
                requests: 15
            ),
            thirtyDays: Self.period(
                dateRange: "Dec 14, 2025 – Jan 12, 2026",
                coveredRange: "Dec 14, 2025 – Jan 12, 2026",
                openCode: OpenCodePeriod(tokens: 5_200, cost: nil),
                codexTokens: 3_800,
                requests: 42
            ),
            allTime: Self.period(
                dateRange: "Saved report history · Dec 1, 2025 – Jan 12, 2026",
                coveredRange: "Dec 1, 2025 – Jan 12, 2026",
                openCode: OpenCodePeriod(tokens: 8_000, cost: "$4.20"),
                codexTokens: 6_000,
                requests: 68
            )
        )

        private static let commandCode = AccountProviderReport(
            id: "command-code",
            name: "Command Code",
            kind: "Billing cycle",
            summary: "2,400 tokens · 18 requests",
            detail: "Since Jan 1 · Separate from the selected period",
            updated: "Current cycle · Retrieved 10:30",
            limitsProviderID: "command-code"
        )

        private static let kimi = AccountProviderReport(
            id: "kimi",
            name: "Kimi Code",
            kind: "Limits only",
            summary: "No token report",
            detail: "Limits only · No calendar report supplied",
            updated: "Limits available",
            limitsProviderID: "kimi"
        )

        private static func period(
            dateRange: String,
            coveredRange: String,
            openCode: OpenCodePeriod,
            codexTokens: Int,
            requests: Int
        ) -> AccountPeriodUsage {
            AccountPeriodUsage(
                dateRange: dateRange,
                confirmedTokens: openCode.tokens + codexTokens,
                isLowerBound: true,
                reportedRequests: requests,
                requestsArePartial: true,
                reportsReceived: 2,
                reportsEligible: 4,
                status: "Partial · 2 of 4 reports · Cached reports included",
                providers: [
                    Self.openCodeReport(openCode, requests: requests, coveredRange: coveredRange),
                    AccountProviderReport(
                        id: "codex",
                        name: "Codex",
                        kind: "Daily report",
                        summary: "\(codexTokens.formatted()) tokens",
                        detail: "Requests and models unavailable · Cached report included",
                        updated: "Covered \(coveredRange) UTC · Retrieved 10:29",
                        limitsProviderID: "codex"
                    ),
                    Self.commandCode,
                    Self.kimi,
                ],
                rows: [
                    ModelUsage(
                        id: "account-model-c",
                        name: "Model C",
                        route: "OpenCode",
                        requests: requests,
                        tokens: openCode.tokens
                    )
                ]
            )
        }

        private static func openCodeReport(
            _ period: OpenCodePeriod,
            requests: Int,
            coveredRange: String
        ) -> AccountProviderReport {
            AccountProviderReport(
                id: "opencode-go",
                name: "OpenCode",
                kind: "Daily report",
                summary: "\(period.tokens.formatted()) tokens · \(requests.formatted()) requests",
                detail: period.cost.map { "Reported \($0) · Selected UTC period" }
                    ?? "Reported cost unavailable for selected UTC period",
                updated: "Covered \(coveredRange) UTC · Retrieved 10:30",
                limitsProviderID: "opencode-go"
            )
        }
    }
#endif
