import CoreGraphics
import Testing

struct OpeningMeasurementIntegrityTests {
    private let activationAt: UInt64 = 1_000_000_000

    private func presentation() -> OpeningPresentation {
        OpeningPresentation(
            periodID: "day",
            totalTokens: 240,
            totalText: "240",
            totalFrame: CGRect(x: 10, y: 10, width: 100, height: 20),
            scrollFrame: CGRect(x: 0, y: 0, width: 300, height: 200),
            switchPeriodID: "week",
            switchFrame: CGRect(x: 10, y: 40, width: 80, height: 30),
            switchReady: true,
            switchPermanentlyDisabled: false,
            refreshPending: true
        )
    }

    private func measurement() -> OpeningMeasurement {
        OpeningMeasurement(
            activationAt: self.activationAt,
            requiredSwitchPeriodID: "week",
            expectedTodayTokens: 240
        )
    }

    @Test
    func sameTextDifferentExactCountFailsTheMeasurement() {
        let compact = TokenFormatter.compact(1_200)
        #expect(compact == TokenFormatter.compact(1_199))
        var presentation = self.presentation()
        presentation.totalTokens = 1_199
        presentation.totalText = compact
        let measurement = OpeningMeasurement(
            activationAt: self.activationAt,
            requiredSwitchPeriodID: "week",
            expectedTodayTokens: 1_200
        )

        #expect(
            measurement.evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: presentation,
                covered: false
            ) == .failed("total-count-mismatch")
        )
    }

    @Test
    func renderedTextMustMatchTheExpectedTodayValue() {
        var presentation = self.presentation()
        presentation.totalText = "241"
        let result = self.measurement().evaluate(
            windowVisibleAt: self.activationAt + 50_000_000,
            contentReadyAt: self.activationAt + 100_000_000,
            presentation: presentation,
            covered: false
        )

        #expect(result == .failed("total-text-mismatch"))
    }

    @Test
    func wrongPeriodOrMissingExpectedValueFailsTheMeasurement() {
        var presentation = self.presentation()
        presentation.periodID = "week"
        #expect(
            self.measurement().evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: presentation,
                covered: false
            ) == .failed("total-period-mismatch")
        )

        presentation = self.presentation()
        let unavailable = OpeningMeasurement(
            activationAt: self.activationAt,
            requiredSwitchPeriodID: "week",
            expectedTodayTokens: nil
        )
        #expect(
            unavailable.evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: presentation,
                covered: false
            ) == .failed("today-unavailable")
        )
    }

    @Test
    func coveredTargetFailsTheMeasurement() {
        let result = self.measurement().evaluate(
            windowVisibleAt: self.activationAt + 50_000_000,
            contentReadyAt: self.activationAt + 100_000_000,
            presentation: self.presentation(),
            covered: true
        )

        #expect(result == .failed("target-covered"))
    }

    @Test
    @MainActor
    func occlusionRequiresTheOwnedPanelAboveBothTargets() {
        let total = CGRect(x: 10, y: 10, width: 100, height: 20)
        let week = CGRect(x: 10, y: 40, width: 80, height: 30)
        let own = self.makeWindowSnapshot(
            number: 7,
            bounds: CGRect(x: 0, y: 0, width: 300, height: 200)
        )
        let other = self.makeWindowSnapshot(
            number: 9,
            bounds: CGRect(x: 0, y: 0, width: 120, height: 40)
        )

        let notCoveredAssessment = OpeningOcclusion.assessment(
            OpeningOcclusion.AssessmentParameters(
                totalFrame: total,
                switchFrame: week,
                windowNumber: 7,
                windows: [own],
                hostView: nil,
                window: nil,
                primaryScreenHeight: 0
            )
        )
        #expect(notCoveredAssessment == .visible)

        let covered1Assessment = OpeningOcclusion.assessment(
            OpeningOcclusion.AssessmentParameters(
                totalFrame: total,
                switchFrame: week,
                windowNumber: 7,
                windows: [other, own],
                hostView: nil,
                window: nil,
                primaryScreenHeight: 0
            )
        )
        #expect(covered1Assessment != .visible)

        let covered2Assessment = OpeningOcclusion.assessment(
            OpeningOcclusion.AssessmentParameters(
                totalFrame: total,
                switchFrame: week,
                windowNumber: 7,
                windows: [],
                hostView: nil,
                window: nil,
                primaryScreenHeight: 0
            )
        )
        #expect(covered2Assessment != .visible)
    }

    private func makeWindowSnapshot(number: Int, bounds: CGRect) -> OpeningWindowSnapshot {
        OpeningWindowSnapshot(
            windowNumber: number,
            bounds: bounds,
            alpha: 1,
            layer: 0
        )
    }
}
