enum UsagePeriod: String, CaseIterable, Identifiable {
    case today
    case sevenDays
    case thirtyDays
    case allTime

    var id: Self { self }
}

struct DashboardSelection: Equatable {
    private(set) var period: UsagePeriod = .today

    mutating func select(_ period: UsagePeriod) {
        self.period = period
    }
}
