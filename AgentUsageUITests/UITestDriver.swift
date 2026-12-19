import XCTest

private struct LaunchConfiguration {
    static let standard = Self(
        fixture: nil,
        appearance: nil,
        delayMilliseconds: 0,
        disablePeriodControls: false,
        largeText: false,
        openingProbePath: nil,
        periodControlDelayMilliseconds: 0
    )

    let fixture: String?
    let appearance: String?
    let delayMilliseconds: Int
    let disablePeriodControls: Bool
    let largeText: Bool
    let openingProbePath: String?
    let periodControlDelayMilliseconds: Int
}

@MainActor
final class UITestDriver {
    let hangTimeout = 5.0
    let assistedSetupTimeout = 120.0
    private var launchedApp: XCUIApplication?
    var destinationOwnership: AssistedProcessOwnership?
    var isAssistedRun = false
    var assistedOwnership: AssistedProcessOwnership?
    var assistedApplicationURL: URL?
    var assistedConfirmationURL: URL?

    func terminate() {
        if self.hasSameLaunchedProcess() {
            self.launchedApp?.terminate()
        } else if self.launchedApp != nil {
            print("ASSISTED_TEARDOWN_SKIPPED process ownership was lost")
        }
        self.destinationOwnership?.cancel()
        self.destinationOwnership = nil
        self.launchedApp = nil
        self.isAssistedRun = false
        self.assistedOwnership?.cancel()
        self.assistedOwnership = nil
        self.assistedApplicationURL = nil
        self.removeAssistedConfirmation()
    }

    func launchApp() -> XCUIApplication {
        self.launch(.standard)
    }

    func launchAppWithSettingsPlacement() -> XCUIApplication {
        self.launch(.standard, placeSettings: true)
    }

    func launchApp(appearance: String) -> XCUIApplication {
        self.launch(
            LaunchConfiguration(
                fixture: nil,
                appearance: appearance,
                delayMilliseconds: 0,
                disablePeriodControls: false,
                largeText: false,
                openingProbePath: nil,
                periodControlDelayMilliseconds: 0
            )
        )
    }

    func launchApp(fixture: String, largeText: Bool) -> XCUIApplication {
        self.launch(
            LaunchConfiguration(
                fixture: fixture,
                appearance: nil,
                delayMilliseconds: 0,
                disablePeriodControls: false,
                largeText: largeText,
                openingProbePath: nil,
                periodControlDelayMilliseconds: 0
            )
        )
    }

    func launchApp(
        delayMilliseconds: Int,
        disablePeriodControls: Bool,
        openingProbePath: String
    ) -> XCUIApplication {
        self.launch(
            LaunchConfiguration(
                fixture: nil,
                appearance: nil,
                delayMilliseconds: delayMilliseconds,
                disablePeriodControls: disablePeriodControls,
                largeText: false,
                openingProbePath: openingProbePath,
                periodControlDelayMilliseconds: 0
            )
        )
    }

    func launchApp(delayMilliseconds: Int, openingProbePath: String) -> XCUIApplication {
        self.launch(
            LaunchConfiguration(
                fixture: nil,
                appearance: nil,
                delayMilliseconds: delayMilliseconds,
                disablePeriodControls: false,
                largeText: false,
                openingProbePath: openingProbePath,
                periodControlDelayMilliseconds: 0
            )
        )
    }

    func launchApp(
        delayMilliseconds: Int,
        periodControlDelayMilliseconds: Int,
        openingProbePath: String
    ) -> XCUIApplication {
        self.launch(
            LaunchConfiguration(
                fixture: nil,
                appearance: nil,
                delayMilliseconds: delayMilliseconds,
                disablePeriodControls: false,
                largeText: false,
                openingProbePath: openingProbePath,
                periodControlDelayMilliseconds: periodControlDelayMilliseconds
            )
        )
    }

    func assertPeriod(_ expected: ExpectedPeriod, in app: XCUIApplication) {
        app.buttons["period-\(expected.id)"].click()
        XCTAssertTrue(
            app.staticTexts["statistics-title"].waitForExistence(timeout: self.hangTimeout)
        )
        let selected = app.buttons["statistics-period-\(expected.id)"]
        XCTAssertTrue(selected.isSelected)
        XCTAssertTrue(self.stringValue("period-range", in: app).contains(expected.range))
        self.assertModel(expected.modelA, in: app)
        self.assertModel(expected.modelB, in: app)
        XCTAssertEqual(
            self.stringValue("statistics-total-requests", in: app),
            "\(expected.totalRequests.formatted(.number)) requests"
        )
        XCTAssertEqual(
            self.stringValue("statistics-total-tokens", in: app),
            "\(expected.totalTokens.formatted(.number)) tokens"
        )
        app.buttons["statistics-back"].click()
        XCTAssertTrue(app.staticTexts["Agents"].waitForExistence(timeout: self.hangTimeout))
        self.assertGOATRows(in: app)
    }

    func assertModel(_ model: ExpectedModel, in app: XCUIApplication) {
        let expected = [
            model.name,
            model.route,
            "\(model.requests.formatted(.number)) requests",
            "\(model.tokens.formatted(.number)) tokens",
        ].joined(separator: ", ")
        XCTAssertEqual(self.element(model.id, in: app).label, expected)
    }

    func assertGOATRows(in app: XCUIApplication) {
        for quota in ExpectedData.goatRows {
            let row = self.element("quota-command-code-\(quota.id)", in: app)
            XCTAssertTrue(row.exists, "Missing quota row \(quota.id)")
            let expected =
                "\(quota.name), \(quota.percent) used, reset \(quota.reset), "
                + "exact reset \(quota.date)"
            XCTAssertEqual(row.label, expected)
        }
    }

    func assertQuotaReset(_ id: String, contains text: String, in app: XCUIApplication) {
        let label = self.element("quota-command-code-\(id)", in: app).label
        XCTAssertTrue(label.contains(text), label)
    }

    func assertFooterReachable(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Settings…"].isHittable)
        XCTAssertTrue(app.buttons["Quit"].isHittable)
    }

    func assertQuotaRowWithinPanel(_ id: String, in app: XCUIApplication) {
        let row = self.element("quota-command-code-\(id)", in: app)
        let panel = app.popovers.firstMatch
        XCTAssertTrue(panel.exists)
        let bounds = panel.frame
        let frame = row.frame
        XCTAssertGreaterThanOrEqual(frame.minX, bounds.minX)
        XCTAssertLessThanOrEqual(frame.maxX, bounds.maxX)
    }

    func assertOpeningReady(in app: XCUIApplication) {
        let control = app.buttons["period-week"]
        XCTAssertTrue(control.waitForExistence(timeout: self.hangTimeout))
        let total = app.buttons["period-day"]
        XCTAssertTrue(total.waitForExistence(timeout: self.hangTimeout))
        XCTAssertEqual(
            total.label,
            "Today, \(ExpectedData.today.totalTokens.formatted(.number)) tokens"
        )
        XCTAssertTrue(self.isUsable(control))
        XCTAssertTrue(self.element("refresh-pending", in: app).exists)
    }

    func stringValue(_ id: String, in app: XCUIApplication) -> String {
        let element = self.element(id, in: app)
        return (element.value as? String) ?? element.label
    }

    func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id]
    }

    func robotMenuItem(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.statusItems["Agent Usage"].menuItems[title]
    }

    func isUsable(_ control: XCUIElement) -> Bool {
        control.exists && control.isEnabled && control.isHittable
    }

    func readReport(from url: URL) -> OpeningProbeReport {
        guard let data = try? Data(contentsOf: url),
            let report = try? JSONDecoder().decode(OpeningProbeReport.self, from: data)
        else {
            return OpeningProbeReport(failure: "missing")
        }
        return report
    }

    private func launch(
        _ configuration: LaunchConfiguration,
        placeSettings: Bool = false
    ) -> XCUIApplication {
        if self.isAssistedRun || self.destinationOwnership != nil, !self.hasSameLaunchedProcess() {
            print("ASSISTED_RELAUNCH_SKIPPED process ownership was lost")
            self.removeAssistedConfirmation()
            return XCUIApplication()
        }
        self.launchedApp?.terminate()
        self.destinationOwnership?.cancel()
        self.destinationOwnership = nil
        self.isAssistedRun = false
        self.assistedOwnership?.cancel()
        self.assistedOwnership = nil
        self.assistedApplicationURL = nil
        self.removeAssistedConfirmation()
        let app = XCUIApplication()
        app.launchEnvironment["AGENT_USAGE_SYNTHETIC_PREVIEW"] = "1"
        if let fixture = configuration.fixture {
            app.launchEnvironment["AGENT_USAGE_FIXTURE"] = fixture
        }
        if let appearance = configuration.appearance {
            app.launchEnvironment["AGENT_USAGE_COLOR_SCHEME"] = appearance
        }
        app.launchEnvironment["AGENT_USAGE_READER_DELAY_MS"] = String(
            configuration.delayMilliseconds
        )
        if configuration.disablePeriodControls {
            app.launchEnvironment["AGENT_USAGE_DISABLE_PERIOD_CONTROLS"] = "1"
        }
        if configuration.largeText {
            app.launchEnvironment["AGENT_USAGE_LARGE_TEXT"] = "1"
        }
        if let openingProbePath = configuration.openingProbePath {
            app.launchEnvironment["AGENT_USAGE_OPENING_PROBE_PATH"] = openingProbePath
        }
        if configuration.periodControlDelayMilliseconds > 0 {
            app.launchEnvironment["AGENT_USAGE_PERIOD_CONTROL_DELAY_MS"] = String(
                configuration.periodControlDelayMilliseconds
            )
        }
        if placeSettings {
            app.launchEnvironment[SettingsTestPlacement.environmentKey] =
                SettingsTestPlacement.enabledValue
        }
        app.launch()
        self.launchedApp = app
        return app
    }
}
