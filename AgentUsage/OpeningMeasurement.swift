import CoreGraphics

struct OpeningSample: Codable, Equatable {
    let activationAt: UInt64
    let windowVisibleAt: UInt64
    let contentReadyAt: UInt64
    let elapsedNanoseconds: UInt64
    let periodID: String
    let totalTokens: Int
    let switchPeriodID: String
    let switchReady: Bool
}

struct OpeningProbeReport: Codable, Equatable {
    var samples: [OpeningSample] = []
    var failure: String?
}

struct OpeningPresentation: Equatable {
    var periodID: String
    var totalTokens: Int
    var totalText: String
    var totalFrame: CGRect
    var scrollFrame: CGRect
    var switchPeriodID: String
    var switchFrame: CGRect
    var switchReady: Bool
    var switchPermanentlyDisabled: Bool
    var refreshPending: Bool
}

struct OpeningPresentationStore {
    private var periodID: String?
    private var totalTokens: Int?
    private var totalText: String?
    private var totalFrame: CGRect?
    private var scrollFrame: CGRect?
    private var switchPeriodID: String?
    private var switchFrame: CGRect?
    private var switchReady = false
    private var switchPermanentlyDisabled = false
    private var refreshPending = false

    mutating func beginActivation(
        refreshPending: Bool,
        switchReady: Bool,
        switchPermanentlyDisabled: Bool
    ) {
        self.refreshPending = refreshPending
        self.switchReady = switchReady
        self.switchPermanentlyDisabled = switchPermanentlyDisabled
    }

    mutating func updateOverviewValue(
        periodID: String,
        totalTokens: Int,
        displayedText: String,
        totalFrame: CGRect
    ) {
        self.periodID = periodID
        self.totalTokens = totalTokens
        self.totalText = displayedText
        self.totalFrame = totalFrame
    }

    mutating func removeOverviewValue(periodID: String) {
        guard self.periodID == periodID else {
            return
        }
        self.periodID = nil
        self.totalTokens = nil
        self.totalText = nil
        self.totalFrame = nil
    }

    mutating func updateScrollFrame(_ scrollFrame: CGRect) {
        self.scrollFrame = scrollFrame
    }

    mutating func removeScrollFrame() {
        self.scrollFrame = nil
    }

    mutating func updateSwitch(
        periodID: String,
        switchFrame: CGRect,
        switchReady: Bool,
        switchPermanentlyDisabled: Bool
    ) {
        self.switchPeriodID = periodID
        self.switchFrame = switchFrame
        self.switchReady = switchReady
        self.switchPermanentlyDisabled = switchPermanentlyDisabled
    }

    mutating func removeSwitch(periodID: String) {
        guard self.switchPeriodID == periodID else {
            return
        }
        self.switchPeriodID = nil
        self.switchFrame = nil
        self.switchReady = false
    }

    mutating func updateRefreshPending(_ refreshPending: Bool) {
        self.refreshPending = refreshPending
    }

    func presentation() -> OpeningPresentation? {
        guard let periodID, let totalTokens, let totalText, let totalFrame,
            let scrollFrame, let switchPeriodID, let switchFrame
        else {
            return nil
        }
        return OpeningPresentation(
            periodID: periodID,
            totalTokens: totalTokens,
            totalText: totalText,
            totalFrame: totalFrame,
            scrollFrame: scrollFrame,
            switchPeriodID: switchPeriodID,
            switchFrame: switchFrame,
            switchReady: self.switchReady,
            switchPermanentlyDisabled: self.switchPermanentlyDisabled,
            refreshPending: self.refreshPending
        )
    }
}

enum OpeningEvaluation: Equatable {
    case waiting
    case failed(String)
    case sample(OpeningSample)
}

private enum OpeningGeometry {
    static func contains(_ rect: CGRect, in area: CGRect) -> Bool {
        !rect.isEmpty && !area.isEmpty
            && rect.minX >= area.minX && rect.maxX <= area.maxX
            && rect.minY >= area.minY && rect.maxY <= area.maxY
    }
}

struct OpeningMeasurement {
    let activationAt: UInt64
    let requiredSwitchPeriodID: String
    let expectedTodayTokens: Int?
    let expectedTodayText: String?
    private let totalPeriodID = "day"

    init(
        activationAt: UInt64,
        requiredSwitchPeriodID: String,
        expectedTodayTokens: Int?
    ) {
        self.activationAt = activationAt
        self.requiredSwitchPeriodID = requiredSwitchPeriodID
        self.expectedTodayTokens = expectedTodayTokens
        self.expectedTodayText = expectedTodayTokens.map { TokenFormatter.compact($0) }
    }

    func evaluate(
        windowVisibleAt: UInt64?,
        contentReadyAt readyTime: @autoclosure () -> UInt64,
        presentation: OpeningPresentation,
        covered: @autoclosure () -> Bool
    ) -> OpeningEvaluation {
        if let failure = self.preReadyFailure(presentation) {
            return .failed(failure)
        }
        guard presentation.switchReady else {
            return .waiting
        }
        if let failure = self.targetFailure(presentation, covered: covered()) {
            return .failed(failure)
        }
        guard let windowVisibleAt else {
            return .waiting
        }
        let contentReadyAt = readyTime()
        guard contentReadyAt >= self.activationAt else {
            return .failed("clock-regression")
        }
        return .sample(
            OpeningSample(
                activationAt: self.activationAt,
                windowVisibleAt: windowVisibleAt,
                contentReadyAt: contentReadyAt,
                elapsedNanoseconds: contentReadyAt - self.activationAt,
                periodID: presentation.periodID,
                totalTokens: presentation.totalTokens,
                switchPeriodID: presentation.switchPeriodID,
                switchReady: true
            )
        )
    }

    private func preReadyFailure(_ presentation: OpeningPresentation) -> String? {
        guard presentation.refreshPending else {
            return "refresh-not-pending"
        }
        guard let expectedTodayTokens = self.expectedTodayTokens,
            let expectedTodayText = self.expectedTodayText
        else {
            return "today-unavailable"
        }
        guard presentation.periodID == self.totalPeriodID else {
            return "total-period-mismatch"
        }
        guard presentation.totalTokens == expectedTodayTokens else {
            return "total-count-mismatch"
        }
        guard presentation.totalText == expectedTodayText else {
            return "total-text-mismatch"
        }
        guard !presentation.switchPermanentlyDisabled else {
            return "control-disabled"
        }
        return nil
    }

    private func targetFailure(
        _ presentation: OpeningPresentation,
        covered: @autoclosure () -> Bool
    ) -> String? {
        guard presentation.switchPeriodID == self.requiredSwitchPeriodID else {
            return "switch-period-mismatch"
        }
        guard OpeningGeometry.contains(presentation.totalFrame, in: presentation.scrollFrame) else {
            return "total-clipped"
        }
        guard OpeningGeometry.contains(presentation.switchFrame, in: presentation.scrollFrame)
        else {
            return "switch-clipped"
        }
        guard !presentation.totalFrame.intersects(presentation.switchFrame) else {
            return "controls-overlap"
        }
        guard !covered() else {
            return "target-covered"
        }
        return nil
    }
}
