import AppKit
import CoreGraphics
import Testing

struct OpeningScreenGeometryTests {
    @Test
    @MainActor
    func hostOrientationAndTranslatedPopoverConvertToQuartzCoordinates() {
        let root = CGRect(x: 10, y: 20, width: 30, height: 40)
        #expect(
            OpeningScreenGeometry.appKitHostRect(
                rootFrame: root,
                hostBoundsHeight: 200,
                hostIsFlipped: true
            ) == root
        )
        let unflipped = OpeningScreenGeometry.appKitHostRect(
            rootFrame: root,
            hostBoundsHeight: 200,
            hostIsFlipped: false
        )
        #expect(unflipped == CGRect(x: 10, y: 140, width: 30, height: 40))
        let translated = unflipped.offsetBy(dx: -200, dy: -100)
        let quartz = OpeningScreenGeometry.quartzRect(
            appKitScreenRect: translated,
            primaryScreenHeight: 900
        )
        #expect(quartz == CGRect(x: -190, y: 820, width: 30, height: 40))
    }

    @Test
    @MainActor
    func negativeDisplayOriginsArePreservedThroughTheConversion() {
        let appKit = CGRect(x: -500, y: -120, width: 80, height: 30)
        let quartz = OpeningScreenGeometry.quartzRect(
            appKitScreenRect: appKit,
            primaryScreenHeight: 1_000
        )
        #expect(quartz == CGRect(x: -500, y: 1_090, width: 80, height: 30))
    }

    @Test
    @MainActor
    func nonzeroHostInsetAndTranslatedWindowUseTheActualHostOrigin() {
        let window = NSWindow(
            contentRect: NSRect(x: -200, y: 300, width: 400, height: 500),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 500))
        window.contentView = content
        let host = NSView(frame: NSRect(x: 37, y: 53, width: 200, height: 300))
        content.addSubview(host)
        let converted = OpeningScreenGeometry.quartzRect(
            rootFrame: CGRect(x: 10, y: 20, width: 30, height: 40),
            hostView: host,
            window: window,
            primaryScreenHeight: 1_000
        )
        #expect(converted == CGRect(x: -153, y: 367, width: 30, height: 40))
    }

    @Test
    @MainActor
    func partialCoverAndAbsentTargetsAreRejected() {
        let target = CGRect(x: 100, y: 100, width: 100, height: 40)
        let own = self.makeWindowSnapshot(
            number: 7,
            bounds: CGRect(x: 0, y: 0, width: 400, height: 300)
        )
        let partialCover = self.makeWindowSnapshot(
            number: 9,
            bounds: CGRect(x: 0, y: 0, width: 120, height: 130)
        )
        let noCover = self.makeWindowSnapshot(
            number: 10,
            bounds: CGRect(x: 0, y: 0, width: 50, height: 50)
        )

        let notCoveredAssessment = OpeningOcclusion.assessment(
            OpeningOcclusion.AssessmentParameters(
                totalFrame: target,
                switchFrame: target.offsetBy(dx: 0, dy: 50),
                windowNumber: 7,
                windows: [noCover, own],
                hostView: nil,
                window: nil,
                primaryScreenHeight: 0
            )
        )
        #expect(notCoveredAssessment == .visible)

        let covered1Assessment = OpeningOcclusion.assessment(
            OpeningOcclusion.AssessmentParameters(
                totalFrame: target,
                switchFrame: target.offsetBy(dx: 0, dy: 50),
                windowNumber: 7,
                windows: [partialCover, own],
                hostView: nil,
                window: nil,
                primaryScreenHeight: 0
            )
        )
        #expect(covered1Assessment != .visible)

        let covered2Assessment = OpeningOcclusion.assessment(
            OpeningOcclusion.AssessmentParameters(
                totalFrame: target,
                switchFrame: target.offsetBy(dx: 0, dy: 50),
                windowNumber: 7,
                windows: [noCover],
                hostView: nil,
                window: nil,
                primaryScreenHeight: 0
            )
        )
        #expect(covered2Assessment != .visible)
    }

    private func makeWindowSnapshot(number: Int, bounds: CGRect) -> OpeningWindowSnapshot {
        OpeningWindowSnapshot(
            windowNumber: number,
            bounds: bounds,
            alpha: 1,
            layer: 0
        )
    }
}
