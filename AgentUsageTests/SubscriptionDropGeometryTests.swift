import CoreGraphics
import XCTest

@MainActor
final class SubscriptionDropGeometryTests: XCTestCase {
    private let visibleIDs = ["a", "b", "c"]
    private let frames: [String: CGRect] = [
        "a": CGRect(x: 0, y: 0, width: 100, height: 90),
        "b": CGRect(x: 0, y: 100, width: 100, height: 90),
        "c": CGRect(x: 0, y: 200, width: 100, height: 90),
    ]

    func testCompleteGeometryRequiresExactLiveVisibleFrames() {
        let ordered = SubscriptionDropGeometry.completeFrames(
            visibleIDs: self.visibleIDs,
            frames: self.frames
        )
        XCTAssertEqual(ordered.count, 3)
        XCTAssertEqual(ordered.map(\.minY), [0, 100, 200])
        XCTAssertTrue(
            SubscriptionDropGeometry.completeFrames(
                visibleIDs: self.visibleIDs,
                frames: ["a": self.frames["a"] ?? .zero]
            ).isEmpty
        )
        var extra = self.frames
        extra["extra"] = .zero
        XCTAssertTrue(
            SubscriptionDropGeometry.completeFrames(
                visibleIDs: self.visibleIDs,
                frames: extra
            ).isEmpty
        )
        var zeroHeight = self.frames
        zeroHeight["b"] = CGRect(x: 0, y: 100, width: 100, height: 0)
        XCTAssertTrue(
            SubscriptionDropGeometry.completeFrames(
                visibleIDs: self.visibleIDs,
                frames: zeroHeight
            ).isEmpty
        )
        XCTAssertTrue(
            SubscriptionDropGeometry.completeFrames(visibleIDs: [], frames: [:]).isEmpty
        )
    }

    func testDestinationsResolveRelativeIdentityOrRejectPartialGeometry() {
        let cases: [(CGFloat, SubscriptionDropDestination?)] = [
            (5, .before("a")),
            (95, .before("b")),
            (150, .before("c")),
            (300, .after("c")),
        ]
        for (locationY, expected) in cases {
            XCTAssertEqual(
                SubscriptionDropGeometry.destination(
                    locationY: locationY,
                    visibleIDs: self.visibleIDs,
                    frames: self.frames
                ),
                expected
            )
        }
        XCTAssertNil(
            SubscriptionDropGeometry.destination(
                locationY: 5,
                visibleIDs: self.visibleIDs,
                frames: ["a": self.frames["a"] ?? .zero]
            )
        )
    }

    func testMarkerResolvesLiveDestinationFrameOrRejectsIncompleteGeometry() {
        XCTAssertEqual(
            SubscriptionDropGeometry.markerY(
                destination: .before("a"),
                visibleIDs: self.visibleIDs,
                frames: self.frames
            ),
            0
        )
        XCTAssertEqual(
            SubscriptionDropGeometry.markerY(
                destination: .before("b"),
                visibleIDs: self.visibleIDs,
                frames: self.frames
            ),
            100
        )
        XCTAssertEqual(
            SubscriptionDropGeometry.markerY(
                destination: .after("c"),
                visibleIDs: self.visibleIDs,
                frames: self.frames
            ),
            290
        )
        XCTAssertNil(
            SubscriptionDropGeometry.markerY(
                destination: .before("missing"),
                visibleIDs: self.visibleIDs,
                frames: self.frames
            )
        )
        XCTAssertNil(
            SubscriptionDropGeometry.markerY(
                destination: .before("a"),
                visibleIDs: self.visibleIDs,
                frames: [:]
            )
        )
    }
}
