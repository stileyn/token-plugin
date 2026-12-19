import CoreGraphics
import Testing

struct OpeningBenchmarkTests {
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

    private func sample(elapsedNanoseconds: UInt64) -> OpeningSample {
        OpeningSample(
            activationAt: self.activationAt,
            windowVisibleAt: self.activationAt + 50_000_000,
            contentReadyAt: self.activationAt + elapsedNanoseconds,
            elapsedNanoseconds: elapsedNanoseconds,
            periodID: "day",
            totalTokens: 240,
            switchPeriodID: "week",
            switchReady: true
        )
    }

    @Test
    func twoHundredMillisecondsIsInclusive() {
        let measurement = self.measurement()
        let result = measurement.evaluate(
            windowVisibleAt: self.activationAt + 50_000_000,
            contentReadyAt: self.activationAt + 200_000_000,
            presentation: self.presentation(),
            covered: false
        )
        let expected = self.sample(elapsedNanoseconds: 200_000_000)

        #expect(result == .sample(expected))
        let samples = Array(repeating: expected, count: OpeningBenchmark.requiredSamples)
        #expect(OpeningBenchmark.accepts(samples))
    }

    @Test
    func justOverTwoHundredMillisecondsFails() {
        let measurement = self.measurement()
        let result = measurement.evaluate(
            windowVisibleAt: self.activationAt + 50_000_000,
            contentReadyAt: self.activationAt + 200_000_001,
            presentation: self.presentation(),
            covered: false
        )
        let expected = self.sample(elapsedNanoseconds: 200_000_001)

        #expect(result == .sample(expected))
        let samples = Array(repeating: expected, count: OpeningBenchmark.requiredSamples)
        #expect(!OpeningBenchmark.accepts(samples))
    }

    @Test
    func oneSlowOutlierIsAllowedButTwoFail() {
        let fast = self.sample(elapsedNanoseconds: 100_000_000)
        let slow = self.sample(elapsedNanoseconds: 1_000_000_000)
        let oneSlow = Array(repeating: fast, count: 19) + [slow]
        let twoSlow = Array(repeating: fast, count: 18) + [slow, slow]

        #expect(OpeningBenchmark.accepts(oneSlow))
        #expect(OpeningBenchmark.p95(oneSlow) == 100_000_000)
        #expect(!OpeningBenchmark.accepts(twoSlow))
    }

    @Test
    func disabledControlFailsTheMeasurement() {
        let measurement = self.measurement()
        var presentation = self.presentation()
        presentation.switchPermanentlyDisabled = true
        presentation.switchReady = false

        #expect(
            measurement.evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: presentation,
                covered: false
            ) == .failed("control-disabled")
        )
    }

    @Test
    func clippedTotalFailsTheMeasurement() {
        let measurement = self.measurement()
        var presentation = self.presentation()
        presentation.totalFrame = CGRect(x: 10, y: 190, width: 100, height: 20)

        #expect(
            measurement.evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: presentation,
                covered: false
            ) == .failed("total-clipped")
        )
    }

    @Test
    func clippedSwitchFailsTheMeasurement() {
        let measurement = self.measurement()
        var presentation = self.presentation()
        presentation.switchFrame = CGRect(x: 10, y: 190, width: 80, height: 30)

        #expect(
            measurement.evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: presentation,
                covered: false
            ) == .failed("switch-clipped")
        )
    }

    @Test
    func overlappingTotalAndSwitchFailTheMeasurement() {
        let measurement = self.measurement()
        var presentation = self.presentation()
        presentation.switchFrame = presentation.totalFrame

        #expect(
            measurement.evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: presentation,
                covered: false
            ) == .failed("controls-overlap")
        )
    }

    @Test
    func adjacentTotalAndSwitchCanBeMeasured() {
        let measurement = self.measurement()
        var presentation = self.presentation()
        presentation.switchFrame = presentation.totalFrame.offsetBy(
            dx: 0,
            dy: presentation.totalFrame.height
        )

        #expect(
            measurement.evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: presentation,
                covered: false
            ) == .sample(self.sample(elapsedNanoseconds: 100_000_000))
        )
    }

    @Test
    func delayedReadinessWaitsThenMeasuresTheTransition() {
        let measurement = self.measurement()
        var presentation = self.presentation()
        presentation.switchReady = false
        let waiting = measurement.evaluate(
            windowVisibleAt: self.activationAt + 50_000_000,
            contentReadyAt: self.activationAt + 100_000_000,
            presentation: presentation,
            covered: false
        )
        #expect(waiting == .waiting)

        presentation.switchReady = true
        let ready = measurement.evaluate(
            windowVisibleAt: self.activationAt + 50_000_000,
            contentReadyAt: self.activationAt + 250_000_000,
            presentation: presentation,
            covered: false
        )
        #expect(ready == .sample(self.sample(elapsedNanoseconds: 250_000_000)))
    }

    @Test
    func missingPendingRefreshFailsTheMeasurement() {
        let measurement = self.measurement()
        var presentation = self.presentation()
        presentation.refreshPending = false

        #expect(
            measurement.evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: presentation,
                covered: false
            ) == .failed("refresh-not-pending")
        )
    }
}
