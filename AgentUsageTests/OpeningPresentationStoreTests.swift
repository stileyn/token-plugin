import CoreGraphics
import Foundation
import Testing

struct OpeningPresentationStoreTests {
    private let activationAt: UInt64 = 1_000_000_000

    private func measurement() -> OpeningMeasurement {
        OpeningMeasurement(
            activationAt: self.activationAt,
            requiredSwitchPeriodID: "week",
            expectedTodayTokens: 240
        )
    }

    private func store() -> OpeningPresentationStore {
        var store = OpeningPresentationStore()
        store.updateOverviewValue(
            periodID: "day",
            totalTokens: 240,
            displayedText: "240",
            totalFrame: CGRect(x: 10, y: 10, width: 100, height: 20)
        )
        store.updateScrollFrame(CGRect(x: 0, y: 0, width: 300, height: 200))
        store.updateSwitch(
            periodID: "week",
            switchFrame: CGRect(x: 10, y: 40, width: 80, height: 30),
            switchReady: true,
            switchPermanentlyDisabled: false
        )
        store.beginActivation(
            refreshPending: true,
            switchReady: true,
            switchPermanentlyDisabled: false
        )
        return store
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
    func unchangedReopenReusesCurrentPresentation() {
        var store = self.store()
        let initial = store.presentation()

        store.beginActivation(
            refreshPending: true,
            switchReady: true,
            switchPermanentlyDisabled: false
        )

        #expect(store.presentation() == initial)
    }

    @Test
    func clippingWhileIdleInvalidatesTheNextOpening() throws {
        var store = self.store()
        store.updateOverviewValue(
            periodID: "day",
            totalTokens: 240,
            displayedText: "240",
            totalFrame: CGRect(x: 10, y: 190, width: 100, height: 20)
        )
        store.beginActivation(
            refreshPending: true,
            switchReady: true,
            switchPermanentlyDisabled: false
        )
        let current = try #require(store.presentation())

        #expect(
            self.measurement().evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: current,
                covered: false
            ) == .failed("total-clipped")
        )
    }

    @Test
    func selectionChangesWhileIdleAreCurrentOnReopen() {
        var store = self.store()
        store.updateOverviewValue(
            periodID: "all",
            totalTokens: 1_200,
            displayedText: "1.2K",
            totalFrame: CGRect(x: 10, y: 20, width: 100, height: 20)
        )
        store.beginActivation(
            refreshPending: true,
            switchReady: true,
            switchPermanentlyDisabled: false
        )
        let current = store.presentation()

        #expect(current?.periodID == "all")
        #expect(current?.totalTokens == 1_200)
        #expect(current?.totalFrame == CGRect(x: 10, y: 20, width: 100, height: 20))
    }

    @Test
    func delayedSwitchCannotReuseReadyStateFromThePreviousOpening() throws {
        var store = self.store()
        store.beginActivation(
            refreshPending: true,
            switchReady: false,
            switchPermanentlyDisabled: false
        )
        let delayed = try #require(store.presentation())
        #expect(
            self.measurement().evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 100_000_000,
                presentation: delayed,
                covered: false
            ) == .waiting
        )
        store.updateSwitch(
            periodID: "week",
            switchFrame: delayed.switchFrame,
            switchReady: true,
            switchPermanentlyDisabled: false
        )
        let ready = try #require(store.presentation())
        #expect(
            self.measurement().evaluate(
                windowVisibleAt: self.activationAt + 50_000_000,
                contentReadyAt: self.activationAt + 250_000_000,
                presentation: ready,
                covered: false
            ) == .sample(self.sample(elapsedNanoseconds: 250_000_000))
        )
    }

    @Test
    func overviewTextTracksTheLatestValueAtomically() {
        var store = self.store()
        store.updateOverviewValue(
            periodID: "day",
            totalTokens: 240,
            displayedText: "240",
            totalFrame: CGRect(x: 10, y: 10, width: 100, height: 20)
        )
        #expect(store.presentation()?.totalText == "240")
        #expect(store.presentation()?.totalTokens == 240)

        store.updateOverviewValue(
            periodID: "day",
            totalTokens: 720,
            displayedText: "720",
            totalFrame: CGRect(x: 10, y: 20, width: 100, height: 20)
        )
        #expect(store.presentation()?.totalText == "720")
    }

    @Test
    func removedTargetsInvalidateRetainedPresentation() {
        var overviewStore = self.store()
        #expect(overviewStore.presentation() != nil)
        overviewStore.removeOverviewValue(periodID: "day")
        #expect(overviewStore.presentation() == nil)

        var switchStore = self.store()
        switchStore.removeSwitch(periodID: "week")
        #expect(switchStore.presentation() == nil)

        var scrollStore = self.store()
        scrollStore.removeScrollFrame()
        #expect(scrollStore.presentation() == nil)
    }

    @Test
    @MainActor
    func detailEntryEndsAnActiveMeasurement() throws {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("opening-probe-detail-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: output)
        }
        let probe = OpeningProbe(
            outputPath: output.path,
            measurementTimeoutNanoseconds: 5_000_000_000,
            screenHeightProvider: { 0 },
            windowProvider: { [] }
        )
        probe.start()
        probe.activationStarted(refreshPending: true, expectedTodayTokens: 240)
        probe.statisticsPresented()
        let data = try Data(contentsOf: output)
        let report = try JSONDecoder().decode(OpeningProbeReport.self, from: data)
        #expect(report.failure == "detail-target")
        #expect(report.samples.isEmpty)
    }

    @Test
    @MainActor
    func removedTargetEndsAnActiveMeasurementOnlyAfterItStaysAbsent() async throws {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("opening-probe-removed-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: output)
        }
        let probe = OpeningProbe(
            outputPath: output.path,
            measurementTimeoutNanoseconds: 50_000_000,
            screenHeightProvider: { 0 },
            windowProvider: { [] }
        )
        probe.start()
        probe.activationStarted(refreshPending: true, expectedTodayTokens: 240)
        probe.overviewValueRemoved(period: .today)
        probe.overviewValuePresented(
            period: .today,
            totalTokens: 240,
            displayedText: "240",
            valueFrame: CGRect(x: 10, y: 10, width: 100, height: 20)
        )
        let unchanged = try Data(contentsOf: output)
        let unchangedReport = try JSONDecoder().decode(OpeningProbeReport.self, from: unchanged)
        #expect(unchangedReport.failure == nil)

        probe.overviewValueRemoved(period: .today)
        try await Task.sleep(for: .milliseconds(30))
        probe.dismissed()
        let data = try Data(contentsOf: output)
        let report = try JSONDecoder().decode(OpeningProbeReport.self, from: data)
        #expect(report.failure == "target-removed")
    }
}
