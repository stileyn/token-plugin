import SwiftUI

enum DashboardViewportMetrics {
    static let initialMinimumHeight: CGFloat = 1
}

struct ControlHeightPreferenceKey: PreferenceKey {
    static let defaultValue = DashboardViewportMetrics.initialMinimumHeight

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct PeriodIntrinsicWidthPreferenceKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]

    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { current, new in max(current, new) }
    }
}

#if DEBUG
    struct DashboardLayoutFramePreferenceKey: PreferenceKey {
        static let defaultValue: [String: CGRect] = [:]

        static func reduce(
            value: inout [String: CGRect],
            nextValue: () -> [String: CGRect]
        ) {
            value.merge(nextValue()) { _, new in new }
        }
    }
#endif

extension View {
    func dashboardLayoutFrame(_ id: String) -> some View {
        #if DEBUG
            self.background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: DashboardLayoutFramePreferenceKey.self,
                        value: [id: proxy.frame(in: .global)]
                    )
                }
            )
        #else
            self
        #endif
    }

    func dashboardMinimumControlHeight() -> some View {
        self.background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: ControlHeightPreferenceKey.self,
                    value: proxy.size.height
                )
            }
        )
    }

    func periodIntrinsicWidth(_ id: String, horizontalInsets: CGFloat) -> some View {
        self.background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: PeriodIntrinsicWidthPreferenceKey.self,
                    value: [id: proxy.size.width + horizontalInsets]
                )
            }
        )
    }
}
