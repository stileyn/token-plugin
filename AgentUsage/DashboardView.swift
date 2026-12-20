import SwiftUI

enum DashboardMetrics {
    static let horizontalPadding = 16.0
    static let sectionPadding = 12.0
    static let footerPadding = 10.0
    static let centerAnchor = 0.5
    static let defaultInvokingAnchor = 0.5
}

struct OverviewScrollOffsetPreferenceKey: PreferenceKey {
    static let defaultValue = 0.0

    static func reduce(value: inout Double, nextValue: () -> Double) {
        value = nextValue()
    }
}

enum OverviewScrollRestoration {
    private static let centerAnchor = 0.5
    private static let axisDivisor = 2.0

    static func anchorY(controlFrame: CGRect, viewportHeight: Double) -> Double {
        let controlHeight = Double(controlFrame.height)
        let travel = viewportHeight - controlHeight
        guard travel > 0 else {
            return Self.centerAnchor
        }
        let desired =
            (Double(controlFrame.midY) - controlHeight / Self.axisDivisor) / travel
        return min(max(desired, 0), 1)
    }
}

struct DashboardView: View {
    @ObservedObject var model: DashboardModel
    let onDismiss: () -> Void
    let onDisplayChange: () -> Void
    let onOpenSettings: () -> Void
    let onOpenSubscriptions: () -> Void
    var onQuit: (() -> Void)?
    @State private var minimumControlHeight = DashboardViewportMetrics.initialMinimumHeight
    @State private var overviewScrollOffset = 0.0
    @State private var overviewViewportHeight = 0.0
    @State private var restoredOverviewToken = 0

    private var contentSizeCategory: ContentSizeCategory? {
        #if DEBUG
            ProcessInfo.processInfo.environment["AGENT_USAGE_LARGE_TEXT"] == "1"
                ? .accessibilityExtraExtraExtraLarge
                : nil
        #else
            nil
        #endif
    }

    private var preferredColorScheme: ColorScheme? {
        #if DEBUG
            switch ProcessInfo.processInfo.environment["AGENT_USAGE_COLOR_SCHEME"] {
            case "light":
                .light

            case "dark":
                .dark

            default:
                nil
            }
        #else
            nil
        #endif
    }

    @ViewBuilder var body: some View {
        if let preferredColorScheme = self.preferredColorScheme {
            self.panelWithSize.environment(\.colorScheme, preferredColorScheme)
        } else {
            self.panelWithSize
        }
    }

    @ViewBuilder private var panelWithSize: some View {
        if let contentSizeCategory = self.contentSizeCategory {
            self.panel.environment(\.sizeCategory, contentSizeCategory)
        } else {
            self.panel
        }
    }

    var currentMinimumControlHeight: CGFloat {
        get { self.minimumControlHeight }
        nonmutating set { self.minimumControlHeight = newValue }
    }

    var currentOverviewScrollOffset: Double {
        get { self.overviewScrollOffset }
        nonmutating set { self.overviewScrollOffset = newValue }
    }

    var currentOverviewViewportHeight: Double {
        get { self.overviewViewportHeight }
        nonmutating set { self.overviewViewportHeight = newValue }
    }

    var currentOverviewRestorationToken: Int {
        get { self.restoredOverviewToken }
        nonmutating set { self.restoredOverviewToken = newValue }
    }
}

#if DEBUG
    #Preview {
        DashboardView(
            model: DashboardModel(snapshot: SyntheticDashboard.current),
            onDismiss: { fatalError("Preview") },
            onDisplayChange: { fatalError("Preview") },
            onOpenSettings: { fatalError("Preview") },
            onOpenSubscriptions: { fatalError("Preview") }
        )
    }

#endif
