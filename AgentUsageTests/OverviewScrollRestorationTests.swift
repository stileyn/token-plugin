import CoreGraphics
import Testing

struct OverviewScrollRestorationTests {
    @Test
    func anchorRestoresTheControlCenterAwayFromTheMidpoint() {
        let frame = CGRect(x: 16, y: 215, width: 100, height: 50)
        let anchor = OverviewScrollRestoration.anchorY(
            controlFrame: frame,
            viewportHeight: 300
        )
        #expect(abs(anchor - 0.86) < 0.000001)
        let restoredCenter = anchor * (300 - frame.height) + frame.height / 2
        #expect(abs(restoredCenter - frame.midY) < 0.000001)
    }

    @Test
    func anchorsClampAtTheScrollLimits() {
        let top = CGRect(x: 0, y: 0, width: 100, height: 50)
        let bottom = CGRect(x: 0, y: 250, width: 100, height: 50)
        #expect(
            OverviewScrollRestoration.anchorY(controlFrame: top, viewportHeight: 300) == 0
        )
        #expect(
            OverviewScrollRestoration.anchorY(controlFrame: bottom, viewportHeight: 300) == 1
        )
        #expect(
            OverviewScrollRestoration.anchorY(
                controlFrame: CGRect(x: 0, y: -100, width: 100, height: 50),
                viewportHeight: 300
            ) == 0
        )
        #expect(
            OverviewScrollRestoration.anchorY(
                controlFrame: CGRect(x: 0, y: 500, width: 100, height: 50),
                viewportHeight: 300
            ) == 1
        )
    }

    @Test
    func aViewportShorterThanTheInvokerUsesTheCenterFallback() {
        let frame = CGRect(x: 0, y: 0, width: 100, height: 50)
        #expect(
            OverviewScrollRestoration.anchorY(controlFrame: frame, viewportHeight: 40) == 0.5
        )
        #expect(
            OverviewScrollRestoration.anchorY(controlFrame: frame, viewportHeight: 50) == 0.5
        )
    }
}
