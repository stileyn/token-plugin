#if DEBUG
    import Combine
    import Foundation

    @MainActor
    final class PeriodControlReadiness: ObservableObject {
        static let shared = PeriodControlReadiness()

        @Published private(set) var isSwitchReady = true
        @Published private(set) var isPermanentlyDisabled = false
        private var generation: UInt64 = 0

        func isReady(for period: UsagePeriod) -> Bool {
            !self.isPermanentlyDisabled && (period != .sevenDays || self.isSwitchReady)
        }

        func activationStarted() {
            self.generation &+= 1
            let activationGeneration = self.generation
            self.isPermanentlyDisabled = SyntheticDashboardConfiguration.periodControlsDisabled
            let delay = SyntheticDashboardConfiguration.periodControlDelayMilliseconds
            self.isSwitchReady = delay == 0
            guard !self.isPermanentlyDisabled, delay > 0 else {
                return
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, self?.generation == activationGeneration else {
                    return
                }
                self?.isSwitchReady = true
            }
        }
    }
#endif
