import AppKit
import XCTest

private let kOpeningTimeout: UInt64 = 2_000_000_000
private let kOpeningOriginX: CGFloat = -200
private let kOpeningOriginY: CGFloat = 300
private let kOpeningWidth: CGFloat = 240
private let kOpeningHeight: CGFloat = 120
private let kOpeningValueWidth: CGFloat = 100
private let kOpeningControlWidth: CGFloat = 80
private let kOpeningControlY: CGFloat = 60
private let kOpeningTargetHeight: CGFloat = 30
private let kOpeningValueInset: CGFloat = 10
private let kOpeningWaitSeconds: TimeInterval = 2
private let kOpeningPollMilliseconds = 5

private final class OpeningVisibleWindow: NSWindow {
    override var isVisible: Bool { true }
}

@MainActor
final class OpeningFixture {
    let output = FileManager.default.temporaryDirectory
        .appendingPathComponent("opening-\(UUID().uuidString).json")
    let window: NSWindow
    let host: NSView
    let screenHeight: CGFloat
    var reads = 0
    var snapshots: [OpeningWindowSnapshot] = []
    lazy var probe = OpeningProbe(
        outputPath: self.output.path,
        measurementTimeoutNanoseconds: kOpeningTimeout,
        screenHeightProvider: { [screenHeight = self.screenHeight] in screenHeight },
        windowProvider: { [weak self] in
            guard let self else {
                return []
            }
            self.reads += 1
            return self.snapshots
        }
    )
    let today = CGRect(
        x: kOpeningValueInset,
        y: kOpeningValueInset,
        width: kOpeningValueWidth,
        height: kOpeningTargetHeight
    )
    let week = CGRect(
        x: kOpeningControlWidth,
        y: kOpeningControlY,
        width: kOpeningControlWidth,
        height: kOpeningTargetHeight
    )

    init(screenHeight: CGFloat, host: NSView?) {
        self.screenHeight = screenHeight
        self.window = OpeningVisibleWindow(
            contentRect: CGRect(
                x: kOpeningOriginX,
                y: kOpeningOriginY,
                width: kOpeningWidth,
                height: kOpeningHeight
            ),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        self.host =
            host
            ?? NSView(
                frame: CGRect(x: 0, y: 0, width: kOpeningWidth, height: kOpeningHeight)
            )
        self.window.contentView = self.host
        self.host.frame = CGRect(x: 0, y: 0, width: kOpeningWidth, height: kOpeningHeight)
        self.snapshots = [
            self.snapshot(
                number: self.window.windowNumber,
                bounds: self.window.frame,
                alpha: 1
            )
        ]
    }

    func snapshot(number: Int, bounds: CGRect, alpha: Double) -> OpeningWindowSnapshot {
        OpeningWindowSnapshot(
            windowNumber: number,
            bounds: OpeningScreenGeometry.quartzRect(
                appKitScreenRect: bounds,
                primaryScreenHeight: self.screenHeight
            ),
            alpha: alpha,
            layer: 0
        )
    }

    func cleanup() {
        self.probe.dismissed()
        self.window.contentView = nil
        try? FileManager.default.removeItem(at: self.output)
    }

    func present() {
        self.probe.presentationStarted(window: self.window, hostView: self.host)
        self.probe.scrollAreaPresented(self.host.bounds)
        self.control(ready: true, disabled: false)
    }

    func control(ready: Bool, disabled: Bool) {
        self.probe.controlPresented(
            period: .sevenDays,
            frame: self.week,
            isReady: ready,
            isPermanentlyDisabled: disabled
        )
    }

    func value(_ tokens: Int, frame: CGRect?) {
        self.probe.overviewValuePresented(
            period: .today,
            totalTokens: tokens,
            displayedText: TokenFormatter.compact(tokens),
            valueFrame: frame ?? self.today
        )
    }

    func begin(_ tokens: Int) {
        self.probe.activationStarted(refreshPending: true, expectedTodayTokens: tokens)
    }

    private func readReport() throws -> OpeningProbeReport {
        try JSONDecoder().decode(OpeningProbeReport.self, from: Data(contentsOf: self.output))
    }

    func report(samples: Int, failure: String?) async throws -> OpeningProbeReport {
        var latest: OpeningProbeReport?
        let deadline = Date().addingTimeInterval(kOpeningWaitSeconds)
        while Date() < deadline {
            self.host.layoutSubtreeIfNeeded()
            self.host.displayIfNeeded()
            if let report = try? self.readReport() {
                latest = report
                if report.failure != nil || report.samples.count >= samples && failure == nil {
                    XCTAssertEqual(report.failure, failure)
                    XCTAssertEqual(report.samples.count, samples)
                    return report
                }
            }
            try await Task.sleep(for: .milliseconds(kOpeningPollMilliseconds))
        }
        XCTFail(
            "Expected \(samples) samples / \(String(describing: failure)); got \(String(describing: latest))"
        )
        throw CocoaError(.fileReadUnknown)
    }
}

@MainActor
final class OpeningExactCountObservationTests: XCTestCase {
    func testExactCountChangesWithSameCompactText() async throws {
        for height: CGFloat in [1_080, 1_440] {
            let fixture = OpeningFixture(screenHeight: height, host: nil)
            defer { fixture.cleanup() }
            fixture.present()
            fixture.value(1_200, frame: nil)
            fixture.begin(1_200)
            let initial = try await fixture.report(samples: 1, failure: nil)
            fixture.value(1_201, frame: nil)
            fixture.begin(1_201)
            let changed = try await fixture.report(samples: 2, failure: nil)
            fixture.probe.dismissed()
            fixture.present()
            fixture.begin(1_201)
            let reopened = try await fixture.report(samples: 3, failure: nil)
            XCTAssertEqual(initial.samples.last?.totalTokens, 1_200)
            XCTAssertEqual(changed.samples.last?.totalTokens, 1_201)
            XCTAssertEqual(reopened.samples.last?.totalTokens, 1_201)
            XCTAssertEqual(Set(reopened.samples.map(\.activationAt)).count, 3)
            XCTAssertEqual(fixture.reads, 3)
        }
    }

    func testStaleObservationFailsWithoutWindowRead() async throws {
        let fixture = OpeningFixture(screenHeight: 1_440, host: nil)
        defer { fixture.cleanup() }
        fixture.present()
        fixture.value(1_200, frame: nil)
        fixture.begin(1_201)
        _ = try await fixture.report(samples: 0, failure: "total-count-mismatch")
        XCTAssertEqual(fixture.reads, 0)
    }

    func testRapidDismissAndPresentationBelongToNewActivation() async throws {
        let fixture = OpeningFixture(screenHeight: 1_080, host: nil)
        defer { fixture.cleanup() }
        fixture.present()
        fixture.value(1_200, frame: nil)
        fixture.begin(1_200)
        fixture.probe.dismissed()
        fixture.present()
        fixture.value(1_201, frame: nil)
        fixture.begin(1_201)
        let report = try await fixture.report(samples: 1, failure: nil)
        XCTAssertEqual(report.samples.last?.totalTokens, 1_201)
        XCTAssertEqual(fixture.reads, 1)
    }
}
