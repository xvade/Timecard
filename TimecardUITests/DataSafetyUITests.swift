import XCTest

/// The screens that report a data file the app can't read or can't write.
final class DataSafetyUITests: XCTestCase {
    private func launchedApp(storage: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_STORAGE"] = storage
        app.launch()
        return app
    }

    /// When the data can't be read, the app says so instead of opening empty,
    /// keeps saying so while it stays unreadable, and only starts empty when
    /// the user explicitly chooses to.
    func testUnreadableDataShowsTheFailureInsteadOfAnEmptyApp() throws {
        let app = launchedApp(storage: "unreadable")

        XCTAssertTrue(app.staticTexts["Couldn't Read Your Data"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Simulated: the data file couldn't be read."].exists,
                      "the underlying error is shown")
        XCTAssertFalse(app.buttons["Edit"].exists, "the normal screens are not offered")
        add(screenshot(app, name: "load-failure"))

        app.buttons["Try Again"].tap()
        XCTAssertTrue(app.staticTexts["Couldn't Read Your Data"].waitForExistence(timeout: 2),
                      "still unreadable, so still reported")

        // Backgrounding and returning retries too, and must not get past it.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["Couldn't Read Your Data"].waitForExistence(timeout: 5))

        app.buttons["Start Empty…"].tap()
        let confirm = app.alerts.buttons["Start Empty"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "starting empty needs confirmation")
        add(screenshot(app, name: "start-empty-confirmation"))
        confirm.tap()

        // The normal screens are back, with nothing in them. (UI tests open on
        // History; Home is one swipe away.)
        XCTAssertTrue(app.staticTexts["No history yet"].waitForExistence(timeout: 5),
                      "after confirming, the app starts empty")
        app.swipeRight()
        XCTAssertTrue(app.staticTexts["No timers yet"].waitForExistence(timeout: 5))
    }

    /// A save that fails is reported on the Home screen, with a retry.
    func testFailedSaveIsReportedOnHome() throws {
        let app = launchedApp(storage: "unwritable")
        app.swipeRight()    // History → Home

        let quick = app.descendants(matching: .any)["timer-Quick"]
        XCTAssertTrue(quick.waitForExistence(timeout: 10))
        quick.tap()         // a change, which the storage refuses to save

        let warning = app.descendants(matching: .any)["save-warning"]
        XCTAssertTrue(warning.waitForExistence(timeout: 3), "the failed save should be reported")
        XCTAssertTrue(app.staticTexts["Changes aren't being saved"].exists)
        XCTAssertTrue(app.staticTexts["Simulated: the data file couldn't be written."].exists)
        add(screenshot(app, name: "save-warning"))

        app.buttons["Retry"].tap()
        XCTAssertTrue(warning.exists, "still failing, so still reported")
    }

    /// An app with no data at all, but an automatic backup beside it, says so
    /// and offers to restore it.
    func testAnEmptyAppWithABackupOffersToRestoreIt() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_SEED"] = "empty"
        app.launchEnvironment["UITEST_BACKUP"] = "1"
        app.launch()
        app.swipeRight()    // History → Home
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10))

        let restore = app.buttons["restore-found-backup"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5), "the backup is offered")
        XCTAssertTrue(app.staticTexts["A backup was found"].exists)
        add(screenshot(app, name: "found-backup"))

        restore.tap()
        XCTAssertTrue(app.descendants(matching: .any)["folder-Work"].waitForExistence(timeout: 5),
                      "the backup's timers are back")
        XCTAssertFalse(restore.exists)
    }

    /// With no backup either, an empty app is just an empty app.
    func testAnEmptyAppWithoutABackupOffersNothing() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_SEED"] = "empty"
        app.launch()
        app.swipeRight()
        XCTAssertTrue(app.staticTexts["No timers yet"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["restore-found-backup"].exists)
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
