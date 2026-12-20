struct ProviderPeriodUsage: Identifiable, Equatable {
    let id: String
    let name: String
    let source: String
    let requests: Int?
    let tokens: Int
}

struct AccountProviderReport: Identifiable, Equatable {
    let id: String
    let name: String
    let kind: String
    let summary: String
    let detail: String
    let updated: String
    let limitsProviderID: String?
}

struct AccountPeriodUsage: Equatable {
    static let empty = Self(
        dateRange: "No account reports",
        confirmedTokens: nil,
        isLowerBound: false,
        reportedRequests: nil,
        requestsArePartial: false,
        reportsReceived: 0,
        reportsEligible: 0,
        status: "Usage reports are off. Local history is configured separately.",
        providers: [],
        rows: []
    )

    let dateRange: String
    let confirmedTokens: Int?
    let isLowerBound: Bool
    let reportedRequests: Int?
    let requestsArePartial: Bool
    let reportsReceived: Int
    let reportsEligible: Int
    let status: String
    let providers: [AccountProviderReport]
    let rows: [ModelUsage]

    var displayedConfirmedTokens: String {
        guard let tokens = self.confirmedTokens else {
            return "Confirmed token total unavailable"
        }
        let prefix = self.isLowerBound ? "≥" : ""
        return "\(prefix)\(TokenFormatter.exact(tokens)) confirmed tokens"
    }

    var displayedReportedRequests: String {
        guard let requests = self.reportedRequests else {
            return "Request count unavailable"
        }
        return "\(TokenFormatter.exact(requests)) reported requests"
            + (self.requestsArePartial ? " · Partial" : "")
    }
}

struct AccountPeriodSnapshots: Equatable {
    static let empty = Self(
        today: .empty,
        sevenDays: .empty,
        thirtyDays: .empty,
        allTime: .empty
    )

    let today: AccountPeriodUsage
    let sevenDays: AccountPeriodUsage
    let thirtyDays: AccountPeriodUsage
    let allTime: AccountPeriodUsage

    static func unavailable(_ status: String) -> Self {
        let usage = AccountPeriodUsage(
            dateRange: AccountPeriodUsage.empty.dateRange,
            confirmedTokens: nil,
            isLowerBound: false,
            reportedRequests: nil,
            requestsArePartial: false,
            reportsReceived: 0,
            reportsEligible: 0,
            status: status,
            providers: [],
            rows: []
        )
        return Self(
            today: usage,
            sevenDays: usage,
            thirtyDays: usage,
            allTime: usage
        )
    }

    func snapshot(for period: UsagePeriod) -> AccountPeriodUsage {
        switch period {
        case .today:
            self.today

        case .sevenDays:
            self.sevenDays

        case .thirtyDays:
            self.thirtyDays

        case .allTime:
            self.allTime
        }
    }
}
