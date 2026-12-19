import Testing

struct DashboardSelectionTests {
    @Test
    func startsWithToday() {
        #expect(DashboardSelection().period == .today)
    }

    @Test
    func selectsEachPeriod() {
        var selection = DashboardSelection()

        for period in UsagePeriod.allCases {
            selection.select(period)
            #expect(selection.period == period)
        }
    }
}
