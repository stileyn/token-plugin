import Foundation
import XCTest

@MainActor
final class AgentUsageUITests: XCTestCase {
    private let driver = UITestDriver()
    private let openingIterations = 20
    private let refreshHoldMilliseconds = 600_000
    private let switchDelayMilliseconds = 250
    private let switchDelayNanoseconds: UInt64 = 250_000_000

    override func setUp() {
        super.setUp()
        self.continueAfterFailure = false
    }

    override func tearDown() async throws {
        self.driver.terminate()
        try await super.tearDown()
    }

    func testApplicationLaunches() {
        let app = self.driver.launchApp()
        XCTAssertTrue(app.exists)
    }

    func testSyntheticDashboardAndPeriodSelection() {
        let app = self.driver.launchApp()
        self.driver.openPanel(in: app)

        XCTAssertTrue(app.staticTexts["Agents"].exists)
        let summary = self.driver.element("agents-activity-summary", in: app)
        XCTAssertTrue(summary.exists)
        XCTAssertEqual(summary.value as? String, ExpectedData.activitySummary)

        for period in [
            ExpectedData.today,
            ExpectedData.week,
            ExpectedData.month,
            ExpectedData.allTime,
            ExpectedData.today,
        ] {
            self.driver.assertPeriod(period, in: app)
        }
        self.driver.assertGOATRows(in: app)
        StatisticsUIAssertions.assertScopes(in: app, driver: self.driver)
    }

    func testCachedOpeningP95DuringDelayedRefresh() {
        let probeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-usage-opening-\(UUID().uuidString).log")
        defer {
            if FileManager.default.fileExists(atPath: probeURL.path) {
                try? FileManager.default.removeItem(at: probeURL)
            }
        }

        let app = self.driver.launchApp(
            delayMilliseconds: self.refreshHoldMilliseconds,
            openingProbePath: probeURL.path
        )
        self.driver.openPanel(in: app)
        self.driver.startDelayedRefresh(in: app)

        for iteration in 0..<self.openingIterations {
            self.driver.clickStatusItem(in: app)
            self.driver.assertOpeningReady(in: app)
            if iteration == 0 {
                let report = self.driver.readReport(from: probeURL)
                XCTAssertGreaterThanOrEqual(
                    report.samples.count,
                    1,
                    "Report: \(report)"
                )
            }
            self.driver.clickStatusItem(in: app)
            XCTAssertTrue(
                app.staticTexts["Agents"].waitForNonExistence(timeout: self.driver.hangTimeout)
            )
        }

        let report = self.driver.readReport(from: probeURL)
        XCTAssertEqual(report.samples.count, self.openingIterations)
        let samples = report.samples
        XCTAssertTrue(
            samples.allSatisfy { sample in
                sample.periodID == ExpectedData.today.id
                    && sample.totalTokens == ExpectedData.today.totalTokens
                    && sample.switchPeriodID == "week"
                    && sample.switchReady
            }
        )
        XCTAssertTrue(
            OpeningBenchmark.accepts(samples),
            "p95: \(String(describing: OpeningBenchmark.p95(samples))), samples: \(samples)"
        )
        print("Cached opening samples: \(samples)")
    }

    func testBenchmarkMeasuresDelayedSevenDaySwitch() throws {
        let probeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-usage-opening-delayed-\(UUID().uuidString).log")
        defer {
            if FileManager.default.fileExists(atPath: probeURL.path) {
                try? FileManager.default.removeItem(at: probeURL)
            }
        }
        let app = self.driver.launchApp(
            delayMilliseconds: self.refreshHoldMilliseconds,
            periodControlDelayMilliseconds: self.switchDelayMilliseconds,
            openingProbePath: probeURL.path
        )
        self.driver.openPanel(in: app)
        self.driver.startDelayedRefresh(in: app)
        self.driver.clickStatusItem(in: app)
        self.driver.assertOpeningReady(in: app)

        let report = self.driver.readReport(from: probeURL)
        XCTAssertEqual(report.samples.count, 1, "Report: \(report)")
        let sample = try XCTUnwrap(report.samples.first)
        XCTAssertEqual(sample.periodID, ExpectedData.today.id)
        XCTAssertEqual(sample.totalTokens, ExpectedData.today.totalTokens)
        XCTAssertEqual(sample.switchPeriodID, "week")
        XCTAssertTrue(sample.switchReady)
        XCTAssertGreaterThanOrEqual(sample.elapsedNanoseconds, self.switchDelayNanoseconds)
    }

    func testBothAppearances() {
        for appearance in ["light", "dark"] {
            let app = self.driver.launchApp(appearance: appearance)
            self.driver.openPanel(in: app)
            XCTAssertTrue(app.staticTexts["Agents"].exists)
            self.driver.assertGOATRows(in: app)
            self.driver.assertFooterReachable(in: app)
            StatisticsUIAssertions.assertScopes(in: app, driver: self.driver)
            XCTAssertTrue(app.staticTexts["Agents"].exists)
            self.driver.assertFooterReachable(in: app)
        }
    }

    func testBenchmarkDetectsStalledControl() {
        let probeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-usage-opening-stalled-\(UUID().uuidString).log")
        defer {
            if FileManager.default.fileExists(atPath: probeURL.path) {
                try? FileManager.default.removeItem(at: probeURL)
            }
        }
        let app: XCUIApplication
        if ProcessInfo.processInfo.environment["AGENT_USAGE_ASSISTED_UI_TESTS"] == "1" {
            guard
                let assistedApp = self.driver.launchAssistedApp(
                    delayMilliseconds: self.refreshHoldMilliseconds,
                    disablePeriodControls: true,
                    openingProbePath: probeURL.path
                )
            else {
                XCTFail("Assisted setup did not return an actionable app")
                return
            }
            app = assistedApp
            print("STALLED_CONTROL_MODE assisted=true")
        } else {
            app = self.driver.launchApp(
                delayMilliseconds: self.refreshHoldMilliseconds,
                disablePeriodControls: true,
                openingProbePath: probeURL.path
            )
            print("STALLED_CONTROL_MODE assisted=false")
        }
        guard self.driver.openPanel(in: app),
            self.driver.startDelayedRefresh(in: app),
            self.driver.clickStatusItem(in: app)
        else {
            return
        }
        XCTAssertTrue(
            app.staticTexts["Agents"].waitForExistence(timeout: self.driver.hangTimeout)
        )

        let control = app.buttons["period-week"]
        XCTAssertTrue(control.waitForExistence(timeout: self.driver.hangTimeout))
        XCTAssertFalse(self.driver.isUsable(control))
        let report = self.driver.readReport(from: probeURL)
        XCTAssertTrue(report.samples.isEmpty)
        XCTAssertEqual(report.failure, "control-disabled")
    }

    func testResetRulesAndAvailabilityRemainReadable() {
        for largeText in [false, true] {
            let monthly = self.driver.launchApp(fixture: "monthly-only", largeText: largeText)
            self.driver.openPanel(in: monthly)
            self.assertResetScenario("monthly-only", in: monthly)

            let firstUse = self.driver.launchApp(fixture: "first-use", largeText: largeText)
            self.driver.openPanel(in: firstUse)
            self.assertResetScenario("first-use", in: firstUse)

            let unavailable = self.driver.launchApp(fixture: "unavailable", largeText: largeText)
            self.driver.openPanel(in: unavailable)
            self.assertUnavailableState(in: unavailable)
        }
    }

    private func assertUnavailableState(in app: XCUIApplication) {
        let unavailableLabel = self.driver.element(
            "quota-opencode-go-opencode-session",
            in: app
        ).label
        let zeroLabel = self.driver.element("quota-kimi-kimi-monthly", in: app).label
        XCTAssertTrue(unavailableLabel.contains("usage unavailable, no meter"))
        XCTAssertTrue(zeroLabel.contains("0% used, empty meter"))
    }

    private func assertResetScenario(_ fixture: String, in app: XCUIApplication) {
        if fixture == "monthly-only" {
            self.driver.assertQuotaReset(
                "command-session",
                contains: "5h · reset unavailable",
                in: app
            )
            self.driver.assertQuotaReset(
                "command-weekly",
                contains: "7d · reset unavailable",
                in: app
            )
        } else {
            self.driver.assertQuotaReset(
                "command-session",
                contains: "5h from first request",
                in: app
            )
            self.driver.assertQuotaReset(
                "command-weekly",
                contains: "7d from first request",
                in: app
            )
        }
        self.driver.assertQuotaReset("command-monthly", contains: "12d 8h", in: app)
        self.driver.assertFooterReachable(in: app)
        for id in ["command-session", "command-weekly", "command-monthly"] {
            self.driver.assertQuotaRowWithinPanel(id, in: app)
        }
    }

    func testDismissalSettingsAndQuit() {
        let app = self.driver.launchApp()
        self.driver.openPanel(in: app)
        StatisticsUIAssertions.assertDismissalAndReset(in: app, driver: self.driver)

        self.driver.clickStatusItem(in: app)
        XCTAssertTrue(
            app.staticTexts["Agents"].waitForNonExistence(timeout: self.driver.hangTimeout)
        )
        self.driver.openPanel(in: app)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(
            app.staticTexts["Agents"].waitForNonExistence(timeout: self.driver.hangTimeout)
        )

        self.driver.openPanel(in: app)
        app.buttons["Settings…"].click()
        let settings = app.staticTexts["Agent Usage Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: self.driver.hangTimeout))
        XCTAssertTrue(
            app.staticTexts["This preview uses sample data. Settings are read-only."].exists
        )
        let settingsWindow = app.windows.firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: self.driver.hangTimeout))
        let closeSettings = settingsWindow.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(closeSettings.waitForExistence(timeout: self.driver.hangTimeout))
        closeSettings.click()
        XCTAssertTrue(settings.waitForNonExistence(timeout: self.driver.hangTimeout))
        self.driver.openPanel(in: app)
        XCTAssertEqual(app.dockItems.count, 0)
        app.buttons["Quit"].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: self.driver.hangTimeout))
    }
}
