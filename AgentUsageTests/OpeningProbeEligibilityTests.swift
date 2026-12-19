import XCTest

@MainActor
final class OpeningProbeEligibilityTests: XCTestCase {
    func testIneligibleTargetsNeverReadWindows() async throws {
        let fixture = OpeningFixture(screenHeight: 1_440, host: nil)
        defer { fixture.cleanup() }
        fixture.present()
        fixture.value(1_200, frame: nil)
        fixture.begin(1_200)
        fixture.control(ready: false, disabled: false)
        for _ in 0..<20 {
            fixture.probe.evaluatePresentation()
            await Task.yield()
        }
        XCTAssertEqual(fixture.reads, 0)
        fixture.control(ready: false, disabled: true)
        fixture.probe.evaluatePresentation()
        _ = try await fixture.report(samples: 0, failure: "control-disabled")
        XCTAssertEqual(fixture.reads, 0)

        fixture.begin(1_201)
        fixture.probe.evaluatePresentation()
        _ = try await fixture.report(samples: 0, failure: "total-count-mismatch")
        XCTAssertEqual(fixture.reads, 0)

        fixture.begin(1_200)
        fixture.control(ready: true, disabled: false)
        fixture.value(
            1_200,
            frame: fixture.today.offsetBy(dx: -100, dy: 0)
        )
        fixture.probe.evaluatePresentation()
        _ = try await fixture.report(samples: 0, failure: "total-clipped")
        XCTAssertEqual(fixture.reads, 0)
        fixture.value(1_200, frame: nil)
        fixture.begin(1_200)
        _ = try await fixture.report(samples: 1, failure: nil)
        XCTAssertEqual(fixture.reads, 1)
    }

    func testOwnershipPrecedesIntersectionsAndReportsEachTarget() async throws {
        for scenario in ["missing-owner", "outside-owner", "today", "week", "visible"] {
            let fixture = OpeningFixture(screenHeight: 1_440, host: nil)
            defer { fixture.cleanup() }
            let owner = try XCTUnwrap(fixture.snapshots.first)
            let today = self.convert(fixture.today, fixture: fixture)
            let week = self.convert(fixture.week, fixture: fixture)
            func cover(_ bounds: CGRect, alpha: Double = 1) -> OpeningWindowSnapshot {
                OpeningWindowSnapshot(
                    windowNumber: owner.windowNumber + 1,
                    bounds: bounds.insetBy(dx: 1, dy: 1),
                    alpha: alpha,
                    layer: 0
                )
            }
            var failure: String?
            switch scenario {
            case "missing-owner":
                fixture.snapshots = [cover(today)]
                failure = "target-covered-today-missing-owner"

            case "outside-owner":
                let smallerOwner = OpeningWindowSnapshot(
                    windowNumber: owner.windowNumber,
                    bounds: today,
                    alpha: 1,
                    layer: 0
                )
                fixture.snapshots = [cover(today), smallerOwner]
                failure = "target-covered-week-outside-owner"

            case "today", "week":
                fixture.snapshots = [cover(scenario == "today" ? today : week), owner]
                failure = "target-covered-\(scenario)-intersection"

            default:
                fixture.snapshots = [
                    cover(today, alpha: 0),
                    owner,
                    cover(week),
                ]
            }
            fixture.present()
            fixture.value(1_200, frame: nil)
            fixture.begin(1_200)
            _ = try await fixture.report(samples: failure == nil ? 1 : 0, failure: failure)
            XCTAssertEqual(fixture.reads, 1, scenario)
        }
    }
    func testTransparentOwnerAndHiddenOrDetachedHostsCannotSample() async throws {
        for scenario in ["transparent-owner", "hidden", "hidden-ancestor", "detached"] {
            let fixture = OpeningFixture(screenHeight: 1_440, host: nil)
            defer { fixture.cleanup() }
            fixture.present()
            fixture.value(1_200, frame: nil)
            let owner = try XCTUnwrap(fixture.snapshots.first)
            switch scenario {
            case "transparent-owner":
                fixture.snapshots = [
                    OpeningWindowSnapshot(
                        windowNumber: owner.windowNumber,
                        bounds: owner.bounds,
                        alpha: 0,
                        layer: owner.layer
                    )
                ]

            case "hidden":
                fixture.host.isHidden = true

            case "hidden-ancestor":
                let parent = NSView(frame: fixture.host.frame)
                fixture.window.contentView = parent
                parent.addSubview(fixture.host)
                parent.isHidden = true

            default:
                fixture.window.contentView = nil
            }
            fixture.begin(1_200)
            let reason =
                scenario == "transparent-owner"
                ? "target-covered-today-transparent-owner"
                : scenario == "detached" ? "host-detached" : "host-hidden"
            _ = try await fixture.report(samples: 0, failure: reason)
            XCTAssertEqual(fixture.reads, scenario == "transparent-owner" ? 1 : 0)
            fixture.probe.dismissed()
            fixture.host.isHidden = false
            fixture.host.removeFromSuperview()
            fixture.window.contentView = fixture.host
            fixture.snapshots = [owner]
            fixture.present()
            fixture.begin(1_200)
            _ = try await fixture.report(samples: 1, failure: nil)
        }
    }

    private func convert(_ frame: CGRect, fixture: OpeningFixture) -> CGRect {
        OpeningScreenGeometry.quartzRect(
            rootFrame: frame,
            hostView: fixture.host,
            window: fixture.window,
            primaryScreenHeight: fixture.screenHeight
        )
    }
}
