import AppKit
import XCTest

private enum AssistedSetupMetrics {
    static let pollInterval = 0.1
}

@MainActor
extension UITestDriver {
    func launchAssistedApp(
        delayMilliseconds: Int,
        disablePeriodControls: Bool,
        openingProbePath: String
    ) -> XCUIApplication? {
        guard let url = self.expectedDebugApplicationURL(),
            Bundle(url: url)?.bundleIdentifier != nil
        else {
            XCTFail("Assisted launch requires a readable expected Debug bundle")
            return nil
        }
        guard self.runningApplications(at: url).isEmpty else {
            XCTFail("Assisted launch requires no existing copy of the expected Debug app")
            return nil
        }
        let app = self.launchApp(
            delayMilliseconds: delayMilliseconds,
            disablePeriodControls: disablePeriodControls,
            openingProbePath: openingProbePath
        )
        self.assistedApplicationURL = url
        self.isAssistedRun = true
        guard self.completeAssistedSetup(in: app) else {
            self.removeAssistedConfirmation()
            return nil
        }
        return app
    }

    func launchAppForOutsideDelivery() -> XCUIApplication? {
        guard let url = self.expectedDebugApplicationURL(),
            self.runningApplications(at: url).isEmpty
        else {
            XCTFail("Outside delivery requires one test-owned Debug launch")
            return nil
        }
        let app = self.launchAppWithSettingsPlacement()
        var ownership = AssistedProcessOwnership(expectedBundleURL: url)
        let bound = ownership.bind(self.runningApplications(at: url))
        self.destinationOwnership = ownership
        guard bound else {
            XCTFail("Outside delivery could not bind the launched process")
            return nil
        }
        return app
    }

    @discardableResult
    func clickStatusItem(in app: XCUIApplication) -> Bool {
        let panelWasVisible = app.staticTexts["Agents"].exists
        guard let item = self.readyStatusItem(in: app) else {
            return false
        }
        if self.isAssistedRun {
            guard self.hasSameLaunchedProcess(),
                app.staticTexts["Agents"].exists == panelWasVisible
            else {
                XCTFail("Agent Usage changed before the assisted status-item input")
                return false
            }
        }
        item.click()
        return true
    }

    @discardableResult
    func rightClickStatusItem(in app: XCUIApplication) -> Bool {
        let panelWasVisible = app.staticTexts["Agents"].exists
        guard let item = self.readyStatusItem(in: app) else {
            return false
        }
        if self.isAssistedRun {
            guard self.hasSameLaunchedProcess(),
                app.staticTexts["Agents"].exists == panelWasVisible
            else {
                XCTFail("Agent Usage changed before the assisted status-item input")
                return false
            }
        }
        item.rightClick()
        return true
    }

    @discardableResult
    func openPanel(in app: XCUIApplication) -> Bool {
        if self.isAssistedRun, app.staticTexts["Agents"].exists {
            print("ASSISTED_PANEL_ALREADY_OPEN")
            return true
        }
        guard self.clickStatusItem(in: app) else {
            return false
        }
        let opened = app.staticTexts["Agents"].waitForExistence(timeout: self.hangTimeout)
        XCTAssertTrue(opened, "Panel did not open after one click")
        return opened
    }

    @discardableResult
    func startDelayedRefresh(in app: XCUIApplication) -> Bool {
        let refresh = app.buttons["refresh-usage"]
        if self.isAssistedRun {
            guard
                self.readyAssistedControl(
                    refresh,
                    in: app,
                    expectedPanelVisible: true
                )
            else {
                return false
            }
        }
        refresh.click()
        let pending = self.element("refresh-pending", in: app)
            .waitForExistence(timeout: self.hangTimeout)
        XCTAssertTrue(pending)
        guard pending, self.clickStatusItem(in: app) else {
            return false
        }
        let dismissed = app.staticTexts["Agents"]
            .waitForNonExistence(timeout: self.hangTimeout)
        XCTAssertTrue(dismissed)
        guard dismissed else {
            return false
        }
        if self.isAssistedRun {
            guard let item = self.readyStatusItem(in: app) else {
                return false
            }
            print("ASSISTED_CLOSE_READY frame=\(item.frame) hittable=\(item.isHittable)")
        }
        return true
    }

    func readyStatusItem(in app: XCUIApplication) -> XCUIElement? {
        guard self.hasSameLaunchedProcess() else {
            XCTFail("Agent Usage process changed during the assisted run")
            return nil
        }
        let item = app.statusItems["Agent Usage"]
        guard item.waitForExistence(timeout: self.hangTimeout) else {
            XCTFail("Agent Usage status item did not appear")
            return nil
        }
        if !self.isAssistedRun {
            app.activate()
        }
        guard item.wait(for: \.isEnabled, toEqual: true, timeout: self.hangTimeout) else {
            XCTFail("Agent Usage status item did not become enabled")
            return nil
        }
        guard item.wait(for: \.isHittable, toEqual: true, timeout: self.hangTimeout) else {
            XCTFail("Agent Usage status item did not become hittable")
            return nil
        }
        guard item.isEnabled, item.isHittable, self.hasSameLaunchedProcess() else {
            XCTFail("Agent Usage status item became unavailable before clicking")
            return nil
        }
        return item
    }

    func hasSameLaunchedProcess() -> Bool {
        if var ownership = self.destinationOwnership {
            let valid = ownership.validate(
                self.runningApplications(at: ownership.expectedBundleURL)
            )
            self.destinationOwnership = ownership
            return valid
        }
        guard self.isAssistedRun else {
            return true
        }
        guard var ownership = self.assistedOwnership else {
            return false
        }
        let valid = ownership.validate(self.currentAssistedProcesses())
        self.assistedOwnership = ownership
        return valid
    }

    func removeAssistedConfirmation() {
        if let url = self.assistedConfirmationURL {
            try? FileManager.default.removeItem(at: url)
        }
        self.assistedConfirmationURL = nil
    }

    private func completeAssistedSetup(in app: XCUIApplication) -> Bool {
        guard let url = self.assistedApplicationURL else {
            XCTFail("Assisted setup requires the expected Debug bundle")
            return false
        }
        var ownership = AssistedProcessOwnership(expectedBundleURL: url)
        guard ownership.bind(self.currentAssistedProcesses()),
            let process = ownership.retained?.processIdentifier
        else {
            XCTFail("Assisted setup could not bind one launched Debug process")
            return false
        }
        self.assistedOwnership = ownership
        self.observeRobot(in: app, phase: "beforeWait")
        guard self.waitForAssistedConfirmation() else {
            return false
        }
        guard self.hasSameLaunchedProcess() else {
            XCTFail("Assisted setup lost process ownership after confirmation")
            return false
        }
        self.observeRobot(in: app, phase: "afterConfirmation")
        guard let item = self.readyStatusItem(in: app) else {
            return false
        }
        let panelVisible = app.staticTexts["Agents"].exists
        print(
            "ASSISTED_SETUP_READY pid=\(process) panelVisible=\(panelVisible) "
                + "frame=\(item.frame) hittable=\(item.isHittable)"
        )
        return true
    }

    private func observeRobot(in app: XCUIApplication, phase: String) {
        let item = app.statusItems["Agent Usage"]
        let exists = item.exists
        let frame = exists ? item.frame : .zero
        let enabled = exists && item.isEnabled
        let hittable = exists && item.isHittable
        let screens = NSScreen.screens.map { NSStringFromRect($0.visibleFrame) }
        print(
            "ASSISTED_ROBOT phase=\(phase) exists=\(exists) enabled=\(enabled) "
                + "frame=\(NSStringFromRect(frame)) hittable=\(hittable) "
                + "agents=\(app.staticTexts["Agents"].exists) screens=\(screens)"
        )
    }

    private func waitForAssistedConfirmation() -> Bool {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-usage-assisted-\(UUID().uuidString).json")
        self.assistedConfirmationURL = url
        print("ASSISTED_SETUP_CONFIRMATION=\(url.path)")
        let deadline = Date().addingTimeInterval(self.assistedSetupTimeout)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: url.path) {
                self.removeAssistedConfirmation()
                print("ASSISTED_SETUP_CONFIRMED")
                return true
            }
            RunLoop.main.run(
                mode: .default,
                before: Date().addingTimeInterval(AssistedSetupMetrics.pollInterval)
            )
        }
        self.removeAssistedConfirmation()
        XCTFail("Assisted setup confirmation timed out")
        return false
    }

    private func readyAssistedControl(
        _ control: XCUIElement,
        in app: XCUIApplication,
        expectedPanelVisible: Bool
    ) -> Bool {
        guard self.hasSameLaunchedProcess(),
            app.staticTexts["Agents"].exists == expectedPanelVisible,
            control.exists,
            control.isEnabled,
            control.isHittable,
            self.hasSameLaunchedProcess()
        else {
            XCTFail("Assisted control is unavailable or its panel state changed")
            return false
        }
        return true
    }

    private func expectedDebugApplicationURL() -> URL? {
        let bundle = Bundle.main.bundleURL
        let products: URL
        if bundle.pathExtension == "xctest" {
            products =
                bundle
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
        } else {
            products = bundle.deletingLastPathComponent()
        }
        let app = products.appendingPathComponent("AgentUsage.app", isDirectory: true)
        return Bundle(url: app) == nil ? nil : app.standardizedFileURL
    }

    private func runningApplications(at url: URL) -> [AssistedProcessReference] {
        guard let identifier = Bundle(url: url)?.bundleIdentifier else {
            return []
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { !$0.isTerminated }
            .map { application in
                AssistedProcessReference(
                    processIdentifier: application.processIdentifier,
                    bundleURL: application.bundleURL,
                    launchDate: application.launchDate,
                    identity: application,
                    terminated: { application.isTerminated },
                    sameInstance: { first, second in
                        guard let firstApplication = first as? NSRunningApplication,
                            let secondApplication = second as? NSRunningApplication
                        else {
                            return false
                        }
                        return firstApplication.isEqual(secondApplication)
                    }
                )
            }
    }

    private func currentAssistedProcesses() -> [AssistedProcessReference] {
        guard let url = self.assistedApplicationURL else {
            return []
        }
        return self.runningApplications(at: url)
    }
}
