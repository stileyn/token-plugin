import XCTest

@MainActor
enum StatisticsUIAssertions {
    static func assertScopes(in app: XCUIApplication, driver: UITestDriver) {
        app.buttons["period-day"].click()
        XCTAssertTrue(
            app.staticTexts["statistics-title"].waitForExistence(timeout: driver.hangTimeout)
        )
        XCTAssertTrue(driver.element("local-statistics-body", in: app).exists)
        XCTAssertFalse(driver.element("account-statistics-body", in: app).exists)
        XCTAssertFalse(driver.element("account-report-coverage", in: app).exists)
        XCTAssertTrue(driver.element("model-a-command", in: app).exists)

        app.radioButtons["All devices"].click()
        XCTAssertTrue(
            driver.element("account-statistics-body", in: app)
                .waitForExistence(timeout: driver.hangTimeout)
        )
        XCTAssertTrue(
            driver.element("local-statistics-body", in: app)
                .waitForNonExistence(timeout: driver.hangTimeout)
        )
        XCTAssertFalse(driver.element("model-a-command", in: app).exists)
        self.assertAccountToday(in: app, driver: driver)
        self.assertGOATDisclosure(in: app, driver: driver)

        app.buttons["statistics-period-month"].click()
        XCTAssertEqual(
            driver.stringValue("statistics-total-tokens", in: app),
            "≥\(ExpectedData.accountMonthConfirmedTokens.formatted(.number)) confirmed tokens"
        )
        XCTAssertTrue(driver.element("account-statistics-body", in: app).exists)
        XCTAssertTrue(driver.element("account-report-coverage", in: app).exists)

        app.radioButtons["This Mac"].click()
        XCTAssertTrue(
            driver.element("local-statistics-body", in: app)
                .waitForExistence(timeout: driver.hangTimeout)
        )
        XCTAssertTrue(
            driver.element("account-statistics-body", in: app)
                .waitForNonExistence(timeout: driver.hangTimeout)
        )
        XCTAssertFalse(driver.element("account-report-coverage", in: app).exists)
        XCTAssertEqual(
            driver.stringValue("statistics-total-tokens", in: app),
            "\(ExpectedData.localMonthTokens.formatted(.number)) tokens"
        )
        XCTAssertTrue(driver.element("model-a-command", in: app).exists)

        app.buttons["statistics-back"].click()
        XCTAssertTrue(app.staticTexts["Agents"].waitForExistence(timeout: driver.hangTimeout))
        XCTAssertTrue(
            app.staticTexts["statistics-title"].waitForNonExistence(timeout: driver.hangTimeout)
        )
        XCTAssertFalse(driver.element("local-statistics-body", in: app).exists)
        XCTAssertFalse(driver.element("account-statistics-body", in: app).exists)
        driver.assertGOATRows(in: app)
    }

    static func assertDismissalAndReset(in app: XCUIApplication, driver: UITestDriver) {
        app.buttons["period-all"].click()
        XCTAssertTrue(
            app.staticTexts["statistics-title"].waitForExistence(timeout: driver.hangTimeout)
        )
        XCTAssertFalse(app.staticTexts["Agents"].exists)
        app.buttons["statistics-close"].click()
        XCTAssertTrue(
            app.staticTexts["statistics-title"].waitForNonExistence(timeout: driver.hangTimeout)
        )
        XCTAssertTrue(
            app.popovers.firstMatch.waitForNonExistence(timeout: driver.hangTimeout)
        )
        driver.openPanel(in: app)
        XCTAssertFalse(app.staticTexts["statistics-title"].exists)
        XCTAssertTrue(app.staticTexts["Agents"].waitForExistence(timeout: driver.hangTimeout))

        app.buttons["period-day"].click()
        XCTAssertTrue(
            app.staticTexts["statistics-title"].waitForExistence(timeout: driver.hangTimeout)
        )
        let localBody = driver.element("local-statistics-body", in: app)
        XCTAssertTrue(localBody.waitForExistence(timeout: driver.hangTimeout))
        XCTAssertFalse(driver.element("account-statistics-body", in: app).exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["Agents"].waitForExistence(timeout: driver.hangTimeout))
        XCTAssertTrue(
            app.staticTexts["statistics-title"].waitForNonExistence(timeout: driver.hangTimeout)
        )
        XCTAssertTrue(localBody.waitForNonExistence(timeout: driver.hangTimeout))
        XCTAssertFalse(driver.element("account-statistics-body", in: app).exists)
        XCTAssertTrue(app.staticTexts["Agents"].exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(
            app.staticTexts["Agents"].waitForNonExistence(timeout: driver.hangTimeout)
        )
        XCTAssertTrue(
            app.popovers.firstMatch.waitForNonExistence(timeout: driver.hangTimeout)
        )
        driver.openPanel(in: app)
        XCTAssertTrue(app.staticTexts["Agents"].waitForExistence(timeout: driver.hangTimeout))
    }

    private static func assertAccountToday(in app: XCUIApplication, driver: UITestDriver) {
        XCTAssertEqual(
            driver.stringValue("statistics-total-tokens", in: app),
            "≥\(ExpectedData.accountTodayConfirmedTokens.formatted(.number)) confirmed tokens"
        )
        XCTAssertEqual(
            driver.stringValue("account-report-coverage", in: app),
            "Reports from 2 of 4"
        )
        XCTAssertEqual(
            driver.stringValue("statistics-total-requests", in: app),
            "\(ExpectedData.reportedTodayRequests.formatted(.number)) reported requests · Partial"
        )
        XCTAssertTrue(driver.element("account-report-opencode-go", in: app).exists)
        XCTAssertTrue(driver.element("account-report-codex", in: app).exists)
        XCTAssertTrue(driver.element("account-model-c", in: app).exists)
    }

    private static func assertGOATDisclosure(in app: XCUIApplication, driver: UITestDriver) {
        let limits = app.buttons["limits-command-code"]
        XCTAssertTrue(limits.waitForExistence(timeout: driver.hangTimeout))
        XCTAssertEqual(limits.value as? String, "Collapsed")
        for quota in ExpectedData.goatRows {
            XCTAssertFalse(
                driver.element("quota-command-code-\(quota.id)", in: app).exists,
                "Collapsed disclosure showed \(quota.id)"
            )
        }
        if !limits.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        limits.click()
        let session = driver.element("quota-command-code-command-session", in: app)
        XCTAssertTrue(session.waitForExistence(timeout: driver.hangTimeout))
        XCTAssertEqual(limits.value as? String, "Expanded")
        driver.assertGOATRows(in: app)
        let updated = driver.element("expanded-limits-updated", in: app)
        XCTAssertTrue(updated.waitForExistence(timeout: driver.hangTimeout))
        XCTAssertEqual(
            driver.stringValue("expanded-limits-updated", in: app),
            "Limits updated \(ExpectedData.quotaUpdated)"
        )

        limits.click()
        XCTAssertTrue(session.waitForNonExistence(timeout: driver.hangTimeout))
        XCTAssertEqual(limits.value as? String, "Collapsed")
        XCTAssertTrue(
            updated.waitForNonExistence(timeout: driver.hangTimeout)
        )
        for quota in ExpectedData.goatRows {
            XCTAssertFalse(driver.element("quota-command-code-\(quota.id)", in: app).exists)
        }
    }
}
