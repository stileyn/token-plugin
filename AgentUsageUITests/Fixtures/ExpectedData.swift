struct ExpectedModel {
    let id: String
    let name: String
    let route: String
    let requests: Int
    let tokens: Int
}

struct ExpectedQuota {
    let id: String
    let name: String
    let percent: String
    let reset: String
    let date: String
}

struct ExpectedPeriod {
    let id: String
    let range: String
    let modelARequests: Int
    let modelATokens: Int
    let modelBRequests: Int
    let modelBTokens: Int
    let totalRequests: Int
    let totalTokens: Int

    var modelA: ExpectedModel {
        ExpectedModel(
            id: "model-a-command",
            name: ExpectedData.modelAName,
            route: ExpectedData.modelARoute,
            requests: self.modelARequests,
            tokens: self.modelATokens
        )
    }

    var modelB: ExpectedModel {
        ExpectedModel(
            id: "model-b-codex",
            name: ExpectedData.modelBName,
            route: ExpectedData.modelBRoute,
            requests: self.modelBRequests,
            tokens: self.modelBTokens
        )
    }
}

enum ExpectedData {
    static let activitySummary = [
        "720 tokens in 7 days", "240 tokens today", "Mostly Model A",
        "Busiest on Sunday", "2 prompts today", "3 sessions today",
    ].joined(separator: ", ")

    static let modelAName = "Model A"
    static let modelARoute = "Command Code via OpenCode"
    static let modelBName = "Model B"
    static let modelBRoute = "Codex"
    static let accountTodayConfirmedTokens = 1_000
    static let accountMonthConfirmedTokens = 9_000
    static let localMonthTokens = 980
    static let reportedTodayRequests = 5
    static let quotaUpdated = "10:35"

    static let today = ExpectedPeriod(
        id: "day",
        range: "Jan 12, 2026",
        modelARequests: 2,
        modelATokens: 150,
        modelBRequests: 1,
        modelBTokens: 90,
        totalRequests: 3,
        totalTokens: 240
    )
    static let week = ExpectedPeriod(
        id: "week",
        range: "Jan 6 – Jan 12, 2026",
        modelARequests: 6,
        modelATokens: 630,
        modelBRequests: 1,
        modelBTokens: 90,
        totalRequests: 7,
        totalTokens: 720
    )
    static let month = ExpectedPeriod(
        id: "month",
        range: "Dec 14, 2025 – Jan 12, 2026",
        modelARequests: 8,
        modelATokens: 800,
        modelBRequests: 2,
        modelBTokens: 180,
        totalRequests: 10,
        totalTokens: 980
    )
    static let allTime = ExpectedPeriod(
        id: "all",
        range: "Dec 1, 2025 – Jan 12, 2026",
        modelARequests: 9,
        modelATokens: 960,
        modelBRequests: 3,
        modelBTokens: 240,
        totalRequests: 12,
        totalTokens: 1_200
    )
    static let goatRows = [
        ExpectedQuota(
            id: "command-session",
            name: "Session (5h)",
            percent: "20%",
            reset: "2h 30m",
            date: "January 12, 2026 at 13:00"
        ),
        ExpectedQuota(
            id: "command-weekly",
            name: "Weekly",
            percent: "40%",
            reset: "3d 6h",
            date: "January 15, 2026 at 16:30"
        ),
        ExpectedQuota(
            id: "command-monthly",
            name: "Monthly",
            percent: "25%",
            reset: "12d 8h",
            date: "January 24, 2026 at 18:30"
        ),
    ]
}
