enum UsagePeriod: String, CaseIterable, Identifiable {
    case today = "day"
    case sevenDays = "week"
    case thirtyDays = "month"
    case allTime = "all"

    var id: Self { self }
}

struct DashboardSelection: Equatable {
    private(set) var period: UsagePeriod = .today

    mutating func select(_ period: UsagePeriod) {
        self.period = period
    }
}
