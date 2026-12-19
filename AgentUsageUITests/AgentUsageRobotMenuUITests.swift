import AppKit
import XCTest

@MainActor
final class AgentUsageRobotMenuUITests: XCTestCase {
    private enum OutsideSurface {
        case overview
        case thisMac
        case allDevices
    }

    private let driver = UITestDriver()

    override func setUp() {
        super.setUp()
        self.continueAfterFailure = false
    }

    override func tearDown() async throws {
        self.driver.terminate()
        try await super.tearDown()
    }

    func testRobotShortcutMenu() {
        let app = self.driver.launchApp()
        guard self.driver.rightClickStatusItem(in: app) else {
            return
        }
        let settings = self.driver.robotMenuItem("Settings…", in: app)
        XCTAssertTrue(settings.waitForExistence(timeout: self.driver.hangTimeout))
        settings.click()
        let coldSettingsTitle = app.staticTexts["Agent Usage Settings"]
        XCTAssertTrue(coldSettingsTitle.waitForExistence(timeout: self.driver.hangTimeout))
        let coldSettingsWindow = app.windows.firstMatch
        let coldClose = coldSettingsWindow.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(coldClose.waitForExistence(timeout: self.driver.hangTimeout))
        coldClose.click()
        XCTAssertTrue(coldSettingsTitle.waitForNonExistence(timeout: self.driver.hangTimeout))

        self.driver.openPanel(in: app)
        guard self.driver.rightClickStatusItem(in: app) else {
            return
        }
        XCTAssertTrue(
            app.staticTexts["Agents"].waitForNonExistence(timeout: self.driver.hangTimeout)
        )
        let refresh = self.driver.robotMenuItem("Refresh", in: app)
        let quit = self.driver.robotMenuItem("Quit", in: app)
        XCTAssertTrue(refresh.waitForExistence(timeout: self.driver.hangTimeout))
        XCTAssertTrue(settings.exists)
        XCTAssertTrue(quit.exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(refresh.waitForNonExistence(timeout: self.driver.hangTimeout))
        XCTAssertFalse(app.staticTexts["Agents"].exists)

        guard self.driver.rightClickStatusItem(in: app) else {
            return
        }
        XCTAssertTrue(settings.waitForExistence(timeout: self.driver.hangTimeout))
        settings.click()
        let settingsTitle = app.staticTexts["Agent Usage Settings"]
        XCTAssertTrue(settingsTitle.waitForExistence(timeout: self.driver.hangTimeout))
        let settingsWindow = app.windows.firstMatch
        let closeSettings = settingsWindow.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(closeSettings.waitForExistence(timeout: self.driver.hangTimeout))
        closeSettings.click()
        XCTAssertTrue(settingsTitle.waitForNonExistence(timeout: self.driver.hangTimeout))

        self.driver.openPanel(in: app)
        XCTAssertTrue(app.staticTexts["Agents"].exists)
        guard self.driver.rightClickStatusItem(in: app) else {
            return
        }
        XCTAssertTrue(quit.waitForExistence(timeout: self.driver.hangTimeout))
        quit.click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: self.driver.hangTimeout))
    }

    private func openSurface(
        _ surface: OutsideSurface,
        in app: XCUIApplication
    ) {
        self.driver.openPanel(in: app)
        switch surface {
        case .overview:
            XCTAssertTrue(
                app.staticTexts["Agents"].waitForExistence(
                    timeout: self.driver.hangTimeout
                )
            )

        case .thisMac:
            app.buttons["period-day"].click()
            XCTAssertTrue(
                self.driver.element("local-statistics-body", in: app)
                    .waitForExistence(timeout: self.driver.hangTimeout)
            )

        case .allDevices:
            app.buttons["period-day"].click()
            app.radioButtons["All devices"].click()
            XCTAssertTrue(
                self.driver.element("account-statistics-body", in: app)
                    .waitForExistence(timeout: self.driver.hangTimeout)
            )
        }
    }

    private func assertOutsideDismissal(_ surface: OutsideSurface) throws {
        guard let app = self.driver.launchAppForOutsideDelivery() else {
            return
        }
        self.driver.openPanel(in: app)
        app.buttons["Settings…"].click()
        let settingsWindow = app.windows["Agent Usage Settings"]
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: self.driver.hangTimeout))
        let close = settingsWindow.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(close.waitForExistence(timeout: self.driver.hangTimeout))

        self.openSurface(surface, in: app)
        try self.requireOutsideDestination(settingsWindow, close: close, in: app)
        XCTAssertTrue(self.driver.hasSameLaunchedProcess())
        close.click()
        XCTAssertTrue(
            app.popovers.firstMatch.waitForNonExistence(timeout: self.driver.hangTimeout)
        )
        XCTAssertTrue(settingsWindow.waitForNonExistence(timeout: self.driver.hangTimeout))
        XCTAssertTrue(
            app.staticTexts["Agent Usage Settings"]
                .waitForNonExistence(timeout: self.driver.hangTimeout)
        )
        XCTAssertTrue(app.exists)

        self.driver.openPanel(in: app)
        XCTAssertTrue(app.staticTexts["Agents"].waitForExistence(timeout: self.driver.hangTimeout))
        XCTAssertFalse(app.staticTexts["statistics-title"].exists)
    }

    private func requireOutsideDestination(
        _ window: XCUIElement,
        close: XCUIElement,
        in app: XCUIApplication
    ) throws {
        let primaryHeight = try XCTUnwrap(NSScreen.screens.first?.frame.height)
        let visibleFrames = NSScreen.screens.map { screen in
            OpeningScreenGeometry.quartzRect(
                appKitScreenRect: screen.visibleFrame,
                primaryScreenHeight: primaryHeight
            )
        }
        XCTAssertTrue(self.driver.hasSameLaunchedProcess())
        let contained = visibleFrames.contains { $0.contains(window.frame) }
        let separate = !window.frame.intersects(app.popovers.firstMatch.frame)
        let closeContained = window.frame.contains(close.frame)
        guard contained, separate, closeContained, close.isEnabled, close.isHittable else {
            throw XCTSkip(
                "No unobscured test-owned Settings destination: contained=\(contained), "
                    + "separate=\(separate), closeContained=\(closeContained), "
                    + "enabled=\(close.isEnabled), hittable=\(close.isHittable)"
            )
        }
    }

    func testOutsideDismissalFromOverviewDeliversClickToSettingsWindow() throws {
        try self.assertOutsideDismissal(.overview)
    }

    func testOutsideDismissalFromThisMacDeliversClickToSettingsWindow() throws {
        try self.assertOutsideDismissal(.thisMac)
    }

    func testOutsideDismissalFromAllDevicesDeliversClickToSettingsWindow() throws {
        try self.assertOutsideDismissal(.allDevices)
    }
}
