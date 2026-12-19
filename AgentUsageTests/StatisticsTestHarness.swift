import SwiftUI

@MainActor
struct StatisticsTestHarness {
    private enum Metrics {
        static let defaultHeight: CGFloat = 1_200
        static let frameWait: TimeInterval = 0.02
    }

    func frames<V: View>(_ view: V) -> [String: CGRect] {
        self.frames(view, width: PanelLayout.preferredWidth, height: Metrics.defaultHeight)
    }

    func frames<V: View>(
        _ view: V,
        width: CGFloat,
        height: CGFloat
    ) -> [String: CGRect] {
        var frames: [String: CGRect] = [:]
        let wrapped = view.onPreferenceChange(DashboardLayoutFramePreferenceKey.self) { newFrames in
            frames = newFrames
        }
        let controller = NSHostingController(rootView: AnyView(wrapped))
        controller.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(Metrics.frameWait))
        controller.view.layoutSubtreeIfNeeded()
        controller.view.displayIfNeeded()
        return frames
    }
}
