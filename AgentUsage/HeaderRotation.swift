enum RotationTiming {
    static let interval = 2.8
    static let fadeOut = 0.15
    static let fadeIn = 0.2
    static let intervalDuration = Duration.seconds(interval)
}

struct HeaderPhrase: Identifiable, Equatable {
    let id: String
    let text: String
}

struct RotationSchedule {
    private var nextStart = RotationTiming.intervalDuration

    mutating func takeNextStart() -> Duration {
        let start = self.nextStart
        self.nextStart += RotationTiming.intervalDuration
        return start
    }
}

struct HeaderRotation {
    enum Phase: Equatable {
        case idle
        case fadeOut
        case fadeIn
    }

    private let fallback = HeaderPhrase(
        id: "unavailable",
        text: PeriodDataStatus.unavailable.fallbackText
    )
    private(set) var phrases: [HeaderPhrase] = []
    private(set) var displayedPhraseID: String?
    private(set) var phase: Phase = .idle
    private(set) var opacity = 1.0

    var currentPhrase: String {
        let displayed = self.phrases.first { phrase in
            phrase.id == self.displayedPhraseID
        }
        return displayed?.text ?? self.phrases.first?.text ?? self.fallback.text
    }

    var canRotate: Bool {
        self.phrases.count > 1
    }

    mutating func updatePhrases(_ phrases: [HeaderPhrase]) {
        self.phrases = phrases
        let containsDisplayed = phrases.contains { phrase in
            phrase.id == self.displayedPhraseID
        }
        if containsDisplayed {
            return
        }
        self.displayedPhraseID = phrases.first?.id ?? self.fallback.id
    }

    mutating func startTransition(reduceMotion: Bool) {
        guard self.canRotate, self.phase == .idle else {
            return
        }
        if reduceMotion {
            self.advance()
        } else {
            self.phase = .fadeOut
            self.opacity = 0
        }
    }

    mutating func swap() {
        self.advance()
        self.phase = .fadeIn
        self.opacity = 1
    }

    mutating func finishTransition() {
        self.phase = .idle
    }

    mutating func cancel() {
        self.phase = .idle
        self.opacity = 1
    }

    private mutating func advance() {
        guard let current = self.displayedPhraseID ?? self.phrases.first?.id,
            let index = self.phrases.firstIndex(where: { phrase in phrase.id == current })
        else {
            self.displayedPhraseID = self.phrases.first?.id
            return
        }
        self.displayedPhraseID = self.phrases[(index + 1) % self.phrases.count].id
    }
}
