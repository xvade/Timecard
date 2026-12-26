import XCTest

/// The misc page: pulled up from Home's header (the opposite of the med page's
/// swipe down), swiped down to leave. Its one button records the time; the
/// most recent entry is shown and can be deleted or given another date and
/// time, as on the med page.
final class MiscUITests: XCTestCase {
    private func launchOnHome(logs: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        if let logs { app.launchEnvironment["UITEST_LOGS"] = logs }
        app.launch()
        app.swipeRight()    // History → Home
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10), "Home should be showing")
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }

    /// Swipes up on the header and waits for the misc page.
    private func openMisc(_ app: XCUIApplication) {
        let header = element(app, "timer-header")
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        header.swipeUp()
        XCTAssertTrue(app.buttons["misc-record"].waitForExistence(timeout: 3),
                      "swiping up on the header shows the misc page")
    }

    private func waitUntilGone(_ element: XCUIElement) {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        wait(for: [gone], timeout: 3)
    }

    func testSwipeUpOnHeaderOpensAndSwipeDownReturns() throws {
        let app = launchOnHome()
        openMisc(app)
        XCTAssertEqual(app.buttons["misc-record"].label, "Record")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'misc-'")).count, 2,
                       "one button to record with, and the handle that goes back")
        XCTAssertFalse(app.buttons["med-40"].exists, "it is not the med page")
        XCTAssertTrue(element(app, "misc-none").exists, "nothing has been recorded yet")
        XCTAssertFalse(app.buttons["Edit"].isHittable, "the page covers Home")
        add(screenshot(app, name: "misc-empty"))

        app.swipeDown()
        waitUntilGone(app.buttons["misc-record"])
        XCTAssertTrue(app.buttons["Edit"].isHittable, "swiping down returns to Home")

        // The handle at the top does the same.
        openMisc(app)
        app.buttons["misc-close"].tap()
        waitUntilGone(app.buttons["misc-record"])

        // The header's swipe down still opens the med page.
        element(app, "timer-header").swipeDown()
        XCTAssertTrue(app.buttons["med-40"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["misc-record"].exists)
    }

    func testRecordingShowsTheMostRecentEntryAndDeleteRemovesIt() throws {
        let app = launchOnHome()
        openMisc(app)

        app.buttons["misc-record"].tap()
        XCTAssertTrue(app.datePickers["misc-last-time"].waitForExistence(timeout: 3),
                      "the entry is shown, with its date and time editable")
        XCTAssertFalse(element(app, "misc-none").exists)
        add(screenshot(app, name: "misc-recorded"))

        // It is still there after leaving the page and coming back.
        app.buttons["misc-close"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 3))
        openMisc(app)
        XCTAssertTrue(app.datePickers["misc-last-time"].exists)

        // A second press, then deleting twice, leaves nothing.
        app.buttons["misc-record"].tap()
        app.buttons["misc-last-delete"].tap()
        add(screenshot(app, name: "misc-delete-confirm"))
        app.buttons["Delete Entry"].tap()
        XCTAssertTrue(app.datePickers["misc-last-time"].waitForExistence(timeout: 3), "the first press is still there")
        XCTAssertFalse(element(app, "misc-none").exists)

        app.buttons["misc-last-delete"].tap()
        app.buttons["Delete Entry"].tap()
        XCTAssertTrue(element(app, "misc-none").waitForExistence(timeout: 3))
    }

    /// The most recent entry's date can be changed, and the change is kept.
    func testEditingTheDateOfTheMostRecentEntry() throws {
        let app = launchOnHome()
        openMisc(app)
        app.buttons["misc-record"].tap()

        // The compact picker is two buttons: the date, then the time.
        let picker = app.datePickers["misc-last-time"]
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        let dateButton = picker.buttons.element(boundBy: 1)
        let today = dateButton.label
        dateButton.tap()

        // The 15th of last month is always in the past.
        let previousMonth = app.buttons["DatePicker.PreviousMonth"]
        XCTAssertTrue(previousMonth.waitForExistence(timeout: 3))
        previousMonth.tap()
        let fifteenth = app.buttons.matching(NSPredicate(format: "label ENDSWITH ' 15'")).firstMatch
        XCTAssertTrue(fifteenth.waitForExistence(timeout: 3))
        fifteenth.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()   // outside the calendar

        let changed = expectation(for: NSPredicate(format: "label != %@ AND label CONTAINS ' 15, '", today),
                                  evaluatedWith: dateButton)
        wait(for: [changed], timeout: 5)
        let edited = dateButton.label
        add(screenshot(app, name: "misc-date-edited"))

        // Kept: leave the page and come back.
        app.buttons["misc-close"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 3))
        openMisc(app)
        XCTAssertEqual(app.datePickers["misc-last-time"].buttons.element(boundBy: 1).label, edited)

        // A press now is the most recent; deleting it shows the edited one again.
        app.buttons["misc-record"].tap()
        let nowShown = expectation(for: NSPredicate(format: "label == %@", today),
                                   evaluatedWith: app.datePickers["misc-last-time"].buttons.element(boundBy: 1))
        wait(for: [nowShown], timeout: 3)
        app.buttons["misc-last-delete"].tap()
        app.buttons["Delete Entry"].tap()
        let back = expectation(for: NSPredicate(format: "label == %@", edited),
                               evaluatedWith: app.datePickers["misc-last-time"].buttons.element(boundBy: 1))
        wait(for: [back], timeout: 3)
    }

    /// A press that can't be written is said so, and no entry is shown for it.
    func testAPressThatCannotBeSavedIsReported() throws {
        let app = launchOnHome(logs: "unwritable")
        openMisc(app)

        app.buttons["misc-record"].tap()
        let alert = app.alerts["Couldn't Save"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["OK"].tap()
        XCTAssertTrue(element(app, "misc-none").exists, "nothing was recorded")
    }
}
