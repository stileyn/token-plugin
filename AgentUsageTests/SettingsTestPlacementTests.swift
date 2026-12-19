import CoreGraphics
import Testing

struct SettingsTestPlacementTests {
    @Test
    func ownedDestinationFitsOppositeAllAnchorCornersOnTranslatedDisplays() throws {
        for origin in [CGPoint.zero, CGPoint(x: -1_280, y: -800)] {
            let visible = CGRect(origin: origin, size: CGSize(width: 1_280, height: 800))
            for right in [false, true] {
                for top in [false, true] {
                    let anchor = CGRect(
                        x: right ? visible.maxX - 30 : visible.minX,
                        y: top ? visible.maxY - 30 : visible.minY,
                        width: 30,
                        height: 30
                    )
                    let obstruction = CGRect(
                        x: right ? visible.maxX - 380 : visible.minX,
                        y: top ? visible.maxY - 500 : visible.minY,
                        width: 380,
                        height: 500
                    )
                    let window = CGRect(x: 0, y: 0, width: 340, height: 200)
                    let frame = try #require(
                        SettingsTestPlacement.frame(
                            windowFrame: window,
                            anchorFrame: anchor,
                            visibleFrame: visible,
                            obstructionFrame: obstruction
                        )
                    )
                    #expect(frame.size == window.size)
                    #expect(visible.contains(frame))
                    #expect(!frame.intersects(anchor))
                    #expect(!frame.intersects(obstruction))
                    #expect(frame.minX == (right ? visible.minX : visible.maxX - window.width))
                    #expect(frame.minY == (top ? visible.minY : visible.maxY - window.height))
                }
            }
        }
    }

    @Test
    func impossibleOrInvalidPlacementReturnsNoDestination() {
        let visible = CGRect(x: 0, y: 0, width: 800, height: 600)
        let anchor = CGRect(x: 760, y: 600, width: 30, height: 20)
        for window in [CGRect.null, .infinite, CGRect(x: 0, y: 0, width: 900, height: 100)] {
            #expect(
                SettingsTestPlacement.frame(
                    windowFrame: window,
                    anchorFrame: anchor,
                    visibleFrame: visible,
                    obstructionFrame: nil
                ) == nil
            )
        }
        #expect(
            SettingsTestPlacement.frame(
                windowFrame: CGRect(x: 0, y: 0, width: 340, height: 200),
                anchorFrame: anchor,
                visibleFrame: visible,
                obstructionFrame: visible
            ) == nil
        )
    }
}
