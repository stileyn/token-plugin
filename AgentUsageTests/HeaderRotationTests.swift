import Testing

struct HeaderRotationTests {
    private let tolerance = 1e-6
    private let phrases = ["one", "two", "three", "four", "five", "six"].map { phrase in
        HeaderPhrase(id: phrase, text: phrase)
    }

    @Test
    func shrinkingFromSixToOneOrEmptyIsSafe() {
        var rotation = HeaderRotation()
        rotation.updatePhrases(self.phrases)
        for _ in 0..<5 {
            rotation.startTransition(reduceMotion: true)
        }
        #expect(rotation.currentPhrase == "six")

        rotation.updatePhrases([HeaderPhrase(id: "only", text: "only")])
        #expect(rotation.currentPhrase == "only")
        #expect(!rotation.canRotate)

        rotation.updatePhrases([])
        #expect(rotation.currentPhrase == "Local history unavailable")
        #expect(!rotation.canRotate)
    }

    @Test
    func validMetricIsHeldAcrossUpdates() {
        var rotation = HeaderRotation()
        rotation.updatePhrases(self.phrases)
        rotation.startTransition(reduceMotion: true)
        let currentID = rotation.displayedPhraseID

        rotation.updatePhrases([
            HeaderPhrase(id: "zero", text: "zero"),
            HeaderPhrase(id: "one", text: "one"),
            HeaderPhrase(id: "two", text: "two"),
            HeaderPhrase(id: "three", text: "three"),
        ])

        #expect(rotation.displayedPhraseID == currentID)
    }

    @Test
    func formattedValueChangesPreserveMetricIdentity() {
        var rotation = HeaderRotation()
        rotation.updatePhrases(self.phrases)
        rotation.startTransition(reduceMotion: true)
        let currentID = rotation.displayedPhraseID

        rotation.updatePhrases(
            self.phrases.map { HeaderPhrase(id: $0.id, text: "\($0.text)-localized") }
        )

        #expect(rotation.displayedPhraseID == currentID)
        #expect(rotation.currentPhrase == "two-localized")
        #expect(rotation.phase == .idle)
    }

    @Test
    func fadePhasesSwapAndWrap() {
        var rotation = HeaderRotation()
        rotation.updatePhrases(self.phrases)

        rotation.startTransition(reduceMotion: false)
        #expect(rotation.phase == .fadeOut)
        #expect(rotation.opacity == 0)

        rotation.swap()
        #expect(rotation.currentPhrase == "two")
        #expect(rotation.phase == .fadeIn)
        #expect(rotation.opacity == 1)

        rotation.finishTransition()
        #expect(rotation.phase == .idle)

        for _ in 0..<5 {
            rotation.startTransition(reduceMotion: true)
        }
        #expect(rotation.currentPhrase == "one")
    }

    @Test
    func reduceMotionChangesInstantly() {
        var rotation = HeaderRotation()
        rotation.updatePhrases(self.phrases)

        rotation.startTransition(reduceMotion: true)

        #expect(rotation.currentPhrase == "two")
        #expect(rotation.phase == .idle)
        #expect(rotation.opacity == 1)
    }

    @Test
    func dismissalRestoresOpacityAndIdleState() {
        var rotation = HeaderRotation()
        rotation.updatePhrases(self.phrases)
        rotation.startTransition(reduceMotion: false)

        rotation.cancel()
        #expect(rotation.phase == .idle)
        #expect(rotation.opacity == 1)

        rotation.startTransition(reduceMotion: false)
        rotation.swap()
        rotation.cancel()
        #expect(rotation.phase == .idle)
        #expect(rotation.opacity == 1)
    }

    @Test
    func cadenceStartsEveryTwoPointEightSeconds() {
        var schedule = RotationSchedule()

        #expect(abs(self.seconds(schedule.takeNextStart()) - 2.8) < self.tolerance)
        #expect(abs(self.seconds(schedule.takeNextStart()) - 5.6) < self.tolerance)
        #expect(abs(self.seconds(schedule.takeNextStart()) - 8.4) < self.tolerance)
    }

    private func seconds(_ duration: Duration) -> Double {
        duration / .seconds(1)
    }

    @Test
    func reopenCreatesOneScheduleFromTheInterval() {
        var schedule = RotationSchedule()
        _ = schedule.takeNextStart()
        _ = schedule.takeNextStart()
        var reopened = RotationSchedule()

        #expect(abs(self.seconds(reopened.takeNextStart()) - 2.8) < self.tolerance)
    }

    @Test
    func actualSixMetricsRotateInOrderWithoutChangingValues() {
        let metrics = SyntheticDashboard.snapshot.headerPhrases
        #expect(
            metrics.map(\.id) == [
                "seven-day-tokens", "today-tokens", "top-model", "busiest-weekday", "today-prompts",
                "today-sessions",
            ]
        )
        var rotation = HeaderRotation()
        rotation.updatePhrases(metrics)
        for phrase in metrics {
            #expect(rotation.currentPhrase == phrase.text)
            rotation.startTransition(reduceMotion: true)
        }
        #expect(rotation.currentPhrase == metrics.first?.text)
        #expect(rotation.phrases == metrics)
        rotation.updatePhrases([metrics[2]])
        rotation.cancel()
        #expect(!rotation.canRotate)
        #expect(rotation.currentPhrase == "Mostly Model A")
    }

    @Test
    func timingMatchesContract() {
        #expect(RotationTiming.interval == 2.8)
        #expect(RotationTiming.fadeOut == 0.15)
        #expect(RotationTiming.fadeIn == 0.2)
    }
}
