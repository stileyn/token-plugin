import Foundation
import Testing

@MainActor
struct MenuBarPresentationTests {
    @Test
    func invalidActivationCanBeFollowedByValidPresentation() {
        var lifecycle = MenuBarPresentationLifecycle()
        var cancellations = 0
        var probeEndings = 0
        let invalid = lifecycle.begin()
        lifecycle.abort(
            invalid,
            cancelSession: { cancellations += 1 },
            endProbe: { probeEndings += 1 }
        )

        let valid = lifecycle.begin()
        lifecycle.complete(valid)
        lifecycle.abort(
            valid,
            cancelSession: { cancellations += 1 },
            endProbe: { probeEndings += 1 }
        )

        #expect(valid != invalid)
        #expect(cancellations == 1)
        #expect(probeEndings == 1)
    }

    @Test
    func abortedActivationDoesNotCancelOrEndProbeTwice() {
        var lifecycle = MenuBarPresentationLifecycle()
        var cancellations = 0
        var probeEndings = 0
        let activation = lifecycle.begin()

        for _ in 0..<2 {
            lifecycle.abort(
                activation,
                cancelSession: { cancellations += 1 },
                endProbe: { probeEndings += 1 }
            )
        }

        #expect(cancellations == 1)
        #expect(probeEndings == 1)
    }

    @Test
    func noOpShowAbortsBeforeAValidActivationCanStart() {
        var lifecycle = MenuBarPresentationLifecycle()
        var cancellations = 0
        var probeEndings = 0
        var presentationStarts = 0

        lifecycle.present(
            prepare: { true },
            show: { false },
            cancelSession: { cancellations += 1 },
            endProbe: { probeEndings += 1 },
            presentationStarted: { presentationStarts += 1 }
        )

        #expect(cancellations == 1)
        #expect(probeEndings == 1)
        #expect(presentationStarts == 0)

        lifecycle.present(
            prepare: { true },
            show: { true },
            cancelSession: { cancellations += 1 },
            endProbe: { probeEndings += 1 },
            presentationStarted: { presentationStarts += 1 }
        )

        #expect(cancellations == 1)
        #expect(probeEndings == 1)
        #expect(presentationStarts == 1)
    }

    @Test
    func staleActivationCannotAffectANewerActivation() {
        var lifecycle = MenuBarPresentationLifecycle()
        var cancellations = 0
        var probeEndings = 0
        let stale = lifecycle.begin()
        let current = lifecycle.begin()

        let staleCompleted = lifecycle.complete(stale)
        #expect(!staleCompleted)
        lifecycle.abort(
            stale,
            cancelSession: { cancellations += 1 },
            endProbe: { probeEndings += 1 }
        )

        #expect(cancellations == 0)
        #expect(probeEndings == 0)
        let currentCompleted = lifecycle.complete(current)
        #expect(currentCompleted)
    }

    @Test
    func failedPresentationEndsProbeBeforeStaleTimeout() async throws {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-usage-aborted-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: output)
        }
        let probe = OpeningProbe(
            outputPath: output.path,
            measurementTimeoutNanoseconds: 1_000_000,
            screenHeightProvider: { 0 },
            windowProvider: { [] }
        )
        probe.start()
        probe.activationStarted(refreshPending: true, expectedTodayTokens: 240)

        probe.presentationFailed()
        try await Task.sleep(for: .milliseconds(20))

        let data = try Data(contentsOf: output)
        let report = try JSONDecoder().decode(OpeningProbeReport.self, from: data)
        #expect(report.samples.isEmpty)
        #expect(report.failure == "presentation-unavailable")
    }
}
