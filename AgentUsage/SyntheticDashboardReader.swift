import Foundation

#if DEBUG
    enum SyntheticDashboardConfiguration {
        static var isEnabled: Bool {
            ProcessInfo.processInfo.environment["AGENT_USAGE_SYNTHETIC_PREVIEW"] == "1"
        }

        static var periodControlsDisabled: Bool {
            ProcessInfo.processInfo.environment["AGENT_USAGE_DISABLE_PERIOD_CONTROLS"] == "1"
        }

        static var periodControlDelayMilliseconds: Int {
            ProcessInfo.processInfo.environment["AGENT_USAGE_PERIOD_CONTROL_DELAY_MS"]
                .flatMap(Int.init) ?? 0
        }
    }

    struct SyntheticDashboardReader: Sendable {
        let delay: Duration

        func read() async -> DashboardSnapshot {
            if self.delay > .zero {
                try? await Task.sleep(for: self.delay)
            }
            return SyntheticDashboard.current
        }
    }
#endif
