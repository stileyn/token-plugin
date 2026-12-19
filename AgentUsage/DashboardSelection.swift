enum UsagePeriod: String, CaseIterable, Identifiable {
    case today = "day"
    case sevenDays = "week"
    case thirtyDays = "month"
    case allTime = "all"

    var id: Self { self }

    var title: String {
        switch self {
        case .today:
            "Today"

        case .sevenDays:
            "7 days"

        case .thirtyDays:
            "30 days"

        case .allTime:
            "All time"
        }
    }
}

enum UsageStatisticsScope: CaseIterable, Identifiable {
    case thisMac
    case allDevices

    var id: Self { self }

    var title: String {
        switch self {
        case .thisMac:
            "This Mac"

        case .allDevices:
            "All devices"
        }
    }
}

enum DashboardPage: Equatable {
    case overview
    case statistics
}

struct DashboardSelection: Equatable {
    private(set) var period: UsagePeriod = .today
    private(set) var scope: UsageStatisticsScope = .thisMac
    private(set) var page: DashboardPage = .overview
    private(set) var invokingPeriod: UsagePeriod?
    private(set) var overviewScrollOffset: Double = 0
    private(set) var invokingAnchorY: Double = 0.5
    private(set) var overviewRestoration = 0
    private(set) var detailResetToken = 0

    mutating func select(_ period: UsagePeriod) {
        guard self.period != period else {
            return
        }
        self.period = period
        self.detailResetToken &+= 1
    }

    mutating func openStatistics(
        for period: UsagePeriod,
        overviewScrollOffset: Double,
        invokingAnchorY: Double
    ) {
        self.page = .statistics
        self.period = period
        self.scope = .thisMac
        self.invokingPeriod = period
        self.overviewScrollOffset = overviewScrollOffset
        self.invokingAnchorY = min(max(invokingAnchorY, 0), 1)
        self.detailResetToken &+= 1
    }

    mutating func selectScope(_ scope: UsageStatisticsScope) {
        guard self.scope != scope else {
            return
        }
        self.scope = scope
        self.detailResetToken &+= 1
    }

    mutating func showOverview() {
        guard self.page == .statistics else {
            return
        }
        self.page = .overview
        self.overviewRestoration &+= 1
    }

    mutating func reset() {
        self = Self()
    }
}
