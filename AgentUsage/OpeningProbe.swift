#if DEBUG
    import AppKit
    import CoreGraphics
    import Foundation

    @MainActor
    final class OpeningProbe {
        private static let defaultMeasurementTimeoutNanoseconds: UInt64 = 5_000_000_000

        static let shared = OpeningProbe(
            outputPath: ProcessInfo.processInfo.environment["AGENT_USAGE_OPENING_PROBE_PATH"],
            measurementTimeoutNanoseconds: OpeningProbe.defaultMeasurementTimeoutNanoseconds,
            screenHeightProvider: { NSScreen.screens.first?.frame.height ?? 0 },
            windowProvider: { OpeningOcclusion.onScreenWindows() }
        )

        private let outputPath: String?
        private let measurementTimeoutNanoseconds: UInt64
        private var report = OpeningProbeReport()
        private var measurement: OpeningMeasurement?
        private var presentationStore = OpeningPresentationStore()
        private var targetsInvalidated = false
        private weak var window: NSWindow?
        private weak var hostView: NSView?
        private var windowVisibleAt: UInt64?
        private var measurementTask: Task<Void, Never>?
        private let screenHeightProvider: () -> CGFloat
        private let windowProvider: () -> [OpeningWindowSnapshot]

        init(
            outputPath: String?,
            measurementTimeoutNanoseconds: UInt64,
            screenHeightProvider: @escaping () -> CGFloat,
            windowProvider: @escaping () -> [OpeningWindowSnapshot]
        ) {
            self.outputPath = outputPath
            self.measurementTimeoutNanoseconds = measurementTimeoutNanoseconds
            self.windowProvider = windowProvider
            self.screenHeightProvider = screenHeightProvider
        }

        func start() {
            self.writeReport()
        }

        func activationStarted(refreshPending: Bool, expectedTodayTokens: Int?) {
            guard self.outputPath != nil else {
                return
            }
            self.measurementTask?.cancel()
            let startedAt = DispatchTime.now().uptimeNanoseconds
            self.measurement = OpeningMeasurement(
                activationAt: startedAt,
                requiredSwitchPeriodID: UsagePeriod.sevenDays.rawValue,
                expectedTodayTokens: expectedTodayTokens
            )
            let readiness = PeriodControlReadiness.shared
            self.presentationStore.beginActivation(
                refreshPending: refreshPending,
                switchReady: readiness.isReady(for: .sevenDays),
                switchPermanentlyDisabled: readiness.isPermanentlyDisabled
            )
            self.report.failure = nil
            self.windowVisibleAt = nil
            self.writeReport()
            self.measurementTask = Task { @MainActor [weak self] in
                await self?.finishOpening(startedAt: startedAt)
            }
        }

        func presentationStarted(window: NSWindow?, hostView: NSView?) {
            self.window = window
            self.hostView = hostView
        }

        func scrollAreaPresented(_ frame: CGRect) {
            guard self.outputPath != nil else {
                return
            }
            self.presentationStore.updateScrollFrame(frame)
            self.reconcileTargetState()
        }

        func scrollAreaRemoved() {
            guard self.outputPath != nil else {
                return
            }
            self.presentationStore.removeScrollFrame()
            self.targetsInvalidated = true
        }

        func overviewValuePresented(
            period: UsagePeriod,
            totalTokens: Int,
            displayedText: String,
            valueFrame: CGRect
        ) {
            guard self.outputPath != nil, period == .today else {
                return
            }
            self.presentationStore.updateOverviewValue(
                periodID: period.rawValue,
                totalTokens: totalTokens,
                displayedText: displayedText,
                totalFrame: valueFrame
            )
            self.reconcileTargetState()
        }

        func overviewValueRemoved(period: UsagePeriod) {
            guard self.outputPath != nil, period == .today else {
                return
            }
            self.presentationStore.removeOverviewValue(periodID: period.rawValue)
            self.targetsInvalidated = true
        }

        func statisticsPresented() {
            guard self.outputPath != nil, self.measurement != nil else {
                return
            }
            self.finish(with: "detail-target")
        }

        func controlPresented(
            period: UsagePeriod,
            frame: CGRect,
            isReady: Bool,
            isPermanentlyDisabled: Bool
        ) {
            guard self.outputPath != nil, period == .sevenDays else {
                return
            }
            self.presentationStore.updateSwitch(
                periodID: period.rawValue,
                switchFrame: frame,
                switchReady: isReady,
                switchPermanentlyDisabled: isPermanentlyDisabled
            )
            self.reconcileTargetState()
        }

        func controlRemoved(period: UsagePeriod) {
            guard self.outputPath != nil, period == .sevenDays else {
                return
            }
            self.presentationStore.removeSwitch(periodID: period.rawValue)
            self.targetsInvalidated = true
        }

        func refreshStateChanged(_ isRefreshing: Bool) {
            guard self.outputPath != nil else {
                return
            }
            self.presentationStore.updateRefreshPending(isRefreshing)
        }

        func presentationFailed() {
            guard self.outputPath != nil, self.measurement != nil else {
                return
            }
            self.finish(with: "presentation-unavailable")
        }

        func dismissed() {
            self.clearMeasurement()
            self.window = nil
            self.hostView = nil
        }

        private func finishOpening(startedAt: UInt64) async {
            while !Task.isCancelled {
                let targetsGone =
                    self.targetsInvalidated && self.presentationStore.presentation() == nil
                if self.measurement != nil, targetsGone {
                    self.finish(with: "target-removed")
                    return
                }
                if let window = self.window, window.isVisible {
                    if self.windowVisibleAt == nil {
                        self.windowVisibleAt = DispatchTime.now().uptimeNanoseconds
                    }
                    window.contentView?.layoutSubtreeIfNeeded()
                    window.displayIfNeeded()
                    self.evaluatePresentation()
                    if self.measurement == nil {
                        return
                    }
                }
                let elapsed = DispatchTime.now().uptimeNanoseconds - startedAt
                if elapsed >= self.measurementTimeoutNanoseconds {
                    self.finish(with: "timeout")
                    return
                }
                try? await Task.sleep(for: .milliseconds(1))
            }
        }

        private func reconcileTargetState() {
            if self.presentationStore.presentation() != nil {
                self.targetsInvalidated = false
            }
        }

        func evaluatePresentation() {
            guard let measurement = self.measurement,
                let window = self.window, window.isVisible
            else {
                return
            }
            if let reason = OpeningOcclusion.hostFailure(host: self.hostView, window: window) {
                self.finish(with: reason)
                return
            }
            guard let presentation = self.presentationStore.presentation() else {
                if self.targetsInvalidated {
                    self.finish(with: "target-removed")
                }
                return
            }

            var occlusionFailure: String?
            let result = measurement.evaluate(
                windowVisibleAt: self.windowVisibleAt,
                contentReadyAt: DispatchTime.now().uptimeNanoseconds,
                presentation: presentation,
                covered: {
                    occlusionFailure = self.occlusionAssessment(presentation).failureReason
                    return occlusionFailure != nil
                }()
            )
            switch result {
            case .waiting:
                return

            case .failed(let reason):
                self.finish(with: occlusionFailure ?? reason)

            case .sample(let sample):
                self.report.samples.append(sample)
                self.writeReport()
                self.clearMeasurement()
            }
        }

        private func occlusionAssessment(
            _ presentation: OpeningPresentation
        ) -> OpeningOcclusionAssessment {
            OpeningOcclusion.assessment(
                OpeningOcclusion.AssessmentParameters(
                    totalFrame: presentation.totalFrame,
                    switchFrame: presentation.switchFrame,
                    windowNumber: self.window?.windowNumber ?? 0,
                    windows: self.windowProvider(),
                    hostView: self.hostView,
                    window: self.window,
                    primaryScreenHeight: self.screenHeightProvider()
                )
            )
        }

        private func finish(with failure: String) {
            self.report.failure = failure
            self.writeReport()
            self.clearMeasurement()
        }

        private func clearMeasurement() {
            self.measurementTask?.cancel()
            self.measurement = nil
            self.windowVisibleAt = nil
            self.measurementTask = nil
        }

        private func writeReport() {
            guard let outputPath = self.outputPath,
                let data = try? JSONEncoder().encode(self.report)
            else {
                return
            }
            try? data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
        }
    }
#endif
