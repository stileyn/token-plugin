import SwiftUI
import Testing

struct DashboardSelectionTests {
    @Test
    func startsWithToday() {
        #expect(DashboardSelection().period == .today)
        #expect(DashboardSelection().scope == .thisMac)
        #expect(DashboardSelection().page == .overview)
        #expect(DashboardSelection().invokingPeriod == nil)
        #expect(DashboardSelection().overviewRestoration == 0)
    }

    @Test
    func selectsEachPeriod() {
        var selection = DashboardSelection()
        for period in UsagePeriod.allCases {
            selection.select(period)
            #expect(selection.period == period)
        }
    }

    @Test
    func statisticsNavigationPreservesIndependentSelections() {
        var selection = DashboardSelection()
        selection.openStatistics(for: .sevenDays, overviewScrollOffset: 0, invokingAnchorY: 0.5)
        #expect(selection.page == .statistics)
        #expect(selection.scope == .thisMac)
        #expect(selection.period == .sevenDays)

        selection.selectScope(.allDevices)
        selection.select(.thirtyDays)
        #expect(selection.page == .statistics)
        #expect(selection.scope == .allDevices)
        #expect(selection.period == .thirtyDays)

        selection.selectScope(.thisMac)
        #expect(selection.period == .thirtyDays)
        selection.showOverview()
        #expect(selection.page == .overview)

        selection.openStatistics(for: .allTime, overviewScrollOffset: 0, invokingAnchorY: 0.5)
        #expect(selection.scope == .thisMac)
        #expect(selection.period == .allTime)
        selection.reset()
        #expect(selection == DashboardSelection())
    }

    @Test
    func invokingControlAndOverviewPositionSurviveSelectionChanges() {
        var selection = DashboardSelection()
        selection.openStatistics(
            for: .allTime,
            overviewScrollOffset: 128,
            invokingAnchorY: 0.75
        )
        selection.selectScope(.allDevices)
        selection.select(.sevenDays)
        selection.selectScope(.thisMac)

        #expect(selection.invokingPeriod == .allTime)
        #expect(selection.overviewScrollOffset == 128)
        #expect(selection.invokingAnchorY == 0.75)
        #expect(selection.period == .sevenDays)
        #expect(selection.page == .statistics)

        let beforeReturn = selection.overviewRestoration
        selection.showOverview()
        #expect(selection.page == .overview)
        #expect(selection.overviewRestoration == beforeReturn + 1)
        #expect(selection.invokingPeriod == .allTime)
        #expect(selection.overviewScrollOffset == 128)

        selection.showOverview()
        #expect(selection.overviewRestoration == beforeReturn + 1)

        selection.openStatistics(
            for: .today,
            overviewScrollOffset: 40,
            invokingAnchorY: 4
        )
        #expect(selection.invokingAnchorY == 1)
        selection.reset()
        #expect(selection.invokingPeriod == nil)
        #expect(selection.overviewRestoration == 0)
        #expect(selection.overviewScrollOffset == 0)
    }

    @Test
    func detailResetTracksOnlyActualSelectionChanges() {
        var selection = DashboardSelection()
        selection.openStatistics(for: .today, overviewScrollOffset: 0, invokingAnchorY: 0.5)
        let afterOpen = selection.detailResetToken
        selection.select(.today)
        selection.selectScope(.thisMac)
        #expect(selection.detailResetToken == afterOpen)

        selection.select(.sevenDays)
        #expect(selection.detailResetToken == afterOpen + 1)
        selection.selectScope(.allDevices)
        #expect(selection.detailResetToken == afterOpen + 2)
        selection.selectScope(.allDevices)
        #expect(selection.detailResetToken == afterOpen + 2)
    }

    @Test
    func shortcutsStayLocalAndRespectModifiers() {
        let localKey: KeyEquivalent = "l"
        let devicesKey: KeyEquivalent = "g"
        let refreshKey: KeyEquivalent = "r"
        let one: KeyEquivalent = "1"
        let four: KeyEquivalent = "4"

        #expect(
            StatisticsShortcut.resolve(key: localKey, hasModifiers: false) == .selectScope(.thisMac)
        )
        #expect(
            StatisticsShortcut.resolve(key: devicesKey, hasModifiers: false)
                == .selectScope(.allDevices))
        #expect(StatisticsShortcut.resolve(key: refreshKey, hasModifiers: false) == .refresh)
        #expect(StatisticsShortcut.resolve(key: one, hasModifiers: false) == .selectPeriod(.today))
        #expect(
            StatisticsShortcut.resolve(key: four, hasModifiers: false) == .selectPeriod(.allTime))
        #expect(StatisticsShortcut.resolve(key: .escape, hasModifiers: false) == nil)
        #expect(StatisticsShortcut.resolve(key: .delete, hasModifiers: false) == .back)
        #expect(StatisticsShortcut.resolve(key: .leftArrow, hasModifiers: false) == .movePeriod(-1))
        #expect(StatisticsShortcut.resolve(key: .rightArrow, hasModifiers: false) == .movePeriod(1))

        #expect(StatisticsShortcut.resolve(key: localKey, hasModifiers: true) == nil)
        #expect(StatisticsShortcut.resolve(key: refreshKey, hasModifiers: true) == nil)
        #expect(StatisticsShortcut.resolve(key: one, hasModifiers: true) == nil)
        #expect(StatisticsShortcut.resolve(key: .escape, hasModifiers: true) == nil)
        #expect(StatisticsShortcut.resolve(key: "x", hasModifiers: false) == nil)

        #expect(StatisticsShortcut.moved(from: .today, by: -1) == .allTime)
        #expect(StatisticsShortcut.moved(from: .allTime, by: 1) == .today)
        #expect(StatisticsShortcut.moved(from: .sevenDays, by: 1) == .thirtyDays)
    }
}
