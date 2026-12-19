import AppKit
import CoreGraphics

@MainActor
enum OpeningScreenGeometry {
    static func appKitHostRect(
        rootFrame: CGRect,
        hostBoundsHeight: CGFloat,
        hostIsFlipped: Bool
    ) -> CGRect {
        guard !hostIsFlipped else {
            return rootFrame
        }
        return CGRect(
            x: rootFrame.minX,
            y: hostBoundsHeight - rootFrame.maxY,
            width: rootFrame.width,
            height: rootFrame.height
        )
    }

    static func quartzRect(
        rootFrame: CGRect,
        hostView: NSView,
        window: NSWindow,
        primaryScreenHeight: CGFloat
    ) -> CGRect {
        let hostFrame = self.appKitHostRect(
            rootFrame: rootFrame,
            hostBoundsHeight: hostView.bounds.height,
            hostIsFlipped: hostView.isFlipped
        )
        let windowFrame = hostView.convert(hostFrame, to: nil)
        let appKitScreenFrame = window.convertToScreen(windowFrame)
        return self.quartzRect(
            appKitScreenRect: appKitScreenFrame,
            primaryScreenHeight: primaryScreenHeight
        )
    }

    static func quartzRect(
        appKitScreenRect: CGRect,
        primaryScreenHeight: CGFloat
    ) -> CGRect {
        CGRect(
            x: appKitScreenRect.minX,
            y: primaryScreenHeight - appKitScreenRect.maxY,
            width: appKitScreenRect.width,
            height: appKitScreenRect.height
        )
    }
}

struct OpeningWindowSnapshot: Equatable, Sendable {
    let windowNumber: Int
    let bounds: CGRect
    let alpha: Double
    let layer: Int
}

enum OpeningProbeTarget: String, Sendable {
    case todayValue = "today"
    case sevenDayButton = "week"
}

enum OpeningOcclusionReason: String, Sendable {
    case invalidInput = "invalid-input"
    case missingOwner = "missing-owner"
    case outsideOwner = "outside-owner"
    case intersectingEntry = "intersection"
    case transparentOwner = "transparent-owner"
}

struct OpeningOcclusionIssue: Equatable, Sendable {
    let target: OpeningProbeTarget
    let reason: OpeningOcclusionReason

    var failureReason: String {
        "target-covered-\(self.target.rawValue)-\(self.reason.rawValue)"
    }
}

enum OpeningOcclusionAssessment: Equatable, Sendable {
    case visible
    case covered(OpeningOcclusionIssue)

    var failureReason: String? {
        guard case .covered(let issue) = self else {
            return nil
        }
        return issue.failureReason
    }
}

enum OpeningOcclusion {
    struct AssessmentParameters: Sendable {
        let totalFrame: CGRect
        let switchFrame: CGRect
        let windowNumber: Int
        let windows: [OpeningWindowSnapshot]
        let hostView: NSView?
        let window: NSWindow?
        let primaryScreenHeight: CGFloat
    }

    @MainActor
    static func hostFailure(host: NSView?, window: NSWindow) -> String? {
        guard let host, host.window === window else {
            return "host-detached"
        }
        return host.isHiddenOrHasHiddenAncestor ? "host-hidden" : nil
    }

    @MainActor
    static func assessment(_ params: AssessmentParameters) -> OpeningOcclusionAssessment {
        let convertedTotalFrame = self.convertToQuartz(
            frame: params.totalFrame,
            hostView: params.hostView,
            window: params.window,
            primaryScreenHeight: params.primaryScreenHeight
        )
        let convertedSwitchFrame = self.convertToQuartz(
            frame: params.switchFrame,
            hostView: params.hostView,
            window: params.window,
            primaryScreenHeight: params.primaryScreenHeight
        )
        return self.assessmentInternal(
            totalFrame: convertedTotalFrame,
            switchFrame: convertedSwitchFrame,
            windowNumber: params.windowNumber,
            windows: params.windows
        )
    }

    @MainActor
    private static func convertToQuartz(
        frame: CGRect,
        hostView: NSView?,
        window: NSWindow?,
        primaryScreenHeight: CGFloat
    ) -> CGRect {
        guard let hostView, let window, !frame.isEmpty else {
            return frame
        }
        return OpeningScreenGeometry.quartzRect(
            rootFrame: frame,
            hostView: hostView,
            window: window,
            primaryScreenHeight: primaryScreenHeight
        )
    }

    private static func assessmentInternal(
        totalFrame: CGRect,
        switchFrame: CGRect,
        windowNumber: Int,
        windows: [OpeningWindowSnapshot]
    ) -> OpeningOcclusionAssessment {
        let targets: [(OpeningProbeTarget, CGRect)] = [
            (.todayValue, totalFrame),
            (.sevenDayButton, switchFrame),
        ]
        guard let ownerIndex = windows.firstIndex(where: { $0.windowNumber == windowNumber }) else {
            return .covered(OpeningOcclusionIssue(target: .todayValue, reason: .missingOwner))
        }
        guard windows[ownerIndex].alpha.isFinite, windows[ownerIndex].alpha > 0 else {
            return .covered(OpeningOcclusionIssue(target: .todayValue, reason: .transparentOwner))
        }
        for (target, frame) in targets {
            guard !frame.isEmpty else {
                return .covered(OpeningOcclusionIssue(target: target, reason: .invalidInput))
            }
            guard windows[ownerIndex].bounds.contains(frame) else {
                return .covered(OpeningOcclusionIssue(target: target, reason: .outsideOwner))
            }
        }
        for entry in windows.prefix(ownerIndex) where entry.alpha > 0 {
            for (target, frame) in targets where entry.bounds.intersects(frame) {
                return .covered(OpeningOcclusionIssue(target: target, reason: .intersectingEntry))
            }
        }
        return .visible
    }

    static func onScreenWindows() -> [OpeningWindowSnapshot] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard
            let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                as? [[String: Any]]
        else {
            return []
        }
        return info.compactMap { entry in
            guard let number = entry[kCGWindowNumber as String] as? Int,
                let boundsEntry = entry[kCGWindowBounds as String] as? [String: Any],
                let boundsX = boundsEntry["X"] as? Double,
                let boundsY = boundsEntry["Y"] as? Double,
                let width = boundsEntry["Width"] as? Double,
                let height = boundsEntry["Height"] as? Double
            else {
                return nil
            }
            return OpeningWindowSnapshot(
                windowNumber: number,
                bounds: CGRect(x: boundsX, y: boundsY, width: width, height: height),
                alpha: entry[kCGWindowAlpha as String] as? Double ?? 1.0,
                layer: entry[kCGWindowLayer as String] as? Int ?? 0
            )
        }
    }
}
