import XCTest

/// The med page: pulled down from Home's header, swiped up to leave. It
/// records one of three doses and shows the most recent entry, which can be
/// deleted or given another date and time.
final class MedUITests: XCTestCase {
    private func launchOnHome() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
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

    /// Swipes down on the header and waits for the med page.
    private func openMeds(_ app: XCUIApplication) {
        let header = element(app, "timer-header")
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        header.swipeDown()
        XCTAssertTrue(app.buttons["med-40"].waitForExistence(timeout: 3), "swiping down on the header shows the med page")
    }

    /// A dose that can't be written is said so, and no entry is shown for it.
    func testADoseThatCannotBeSavedIsReported() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_LOGS"] = "unwritable"
        app.launch()
        app.swipeRight()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10), "Home should be showing")
        openMeds(app)

        app.buttons["med-40"].tap()
        let alert = app.alerts["Couldn't Save"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["OK"].tap()
        XCTAssertTrue(element(app, "med-none").exists, "nothing was recorded")
    }

    func testSwipeDownOnHeaderOpensAndSwipeUpReturns() throws {
        let app = launchOnHome()
        openMeds(app)
        XCTAssertTrue(app.buttons["med-0"].exists)
        XCTAssertTrue(app.buttons["med-50"].exists)
        XCTAssertEqual(app.buttons["med-0"].label, "0 mg")
        XCTAssertEqual(app.buttons["med-40"].label, "40 mg")
        XCTAssertEqual(app.buttons["med-50"].label, "50 mg")
        XCTAssertTrue(element(app, "med-none").exists, "nothing has been recorded yet")
        XCTAssertFalse(app.buttons["Edit"].isHittable, "the page covers Home")
        add(screenshot(app, name: "med-empty"))

        app.swipeUp()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["med-40"])
        wait(for: [gone], timeout: 3)
        XCTAssertTrue(app.buttons["Edit"].isHittable, "swiping up returns to Home")

        // The handle at the bottom does the same.
        openMeds(app)
        app.buttons["med-close"].tap()
        let goneAgain = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["med-40"])
        wait(for: [goneAgain], timeout: 3)
    }

    func testRecordingShowsTheMostRecentEntryAndDeleteRemovesIt() throws {
        let app = launchOnHome()
        openMeds(app)

        app.buttons["med-40"].tap()
        let dose = element(app, "med-last-dose")
        XCTAssertTrue(dose.waitForExistence(timeout: 3))
        XCTAssertEqual(dose.label, "40 mg")
        XCTAssertTrue(element(app, "med-last-time").exists, "its date and time can be edited")
        add(screenshot(app, name: "med-recorded"))

        app.buttons["med-50"].tap()
        XCTAssertEqual(dose.label, "50 mg", "the newer entry is now the most recent")

        // It is still there after leaving the page and coming back.
        app.buttons["med-close"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 3))
        openMeds(app)
        XCTAssertEqual(element(app, "med-last-dose").label, "50 mg")

        // Deleting shows the one before it; deleting that leaves nothing.
        app.buttons["med-last-delete"].tap()
        add(screenshot(app, name: "med-delete-confirm"))
        app.buttons["Delete Entry"].tap()
        let back = expectation(for: NSPredicate(format: "label == '40 mg'"), evaluatedWith: dose)
        wait(for: [back], timeout: 3)

        app.buttons["med-last-delete"].tap()
        app.buttons["Delete Entry"].tap()
        XCTAssertTrue(element(app, "med-none").waitForExistence(timeout: 3))
    }

    /// The most recent entry's date can be changed, and the change is kept.
    func testEditingTheDateOfTheMostRecentEntry() throws {
        let app = launchOnHome()
        openMeds(app)
        app.buttons["med-40"].tap()
        XCTAssertTrue(element(app, "med-last-dose").waitForExistence(timeout: 3))

        // The compact picker is two buttons: the date, then the time.
        let picker = app.datePickers["med-last-time"]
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
        add(screenshot(app, name: "med-date-picking"))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()   // outside the calendar

        let changed = expectation(for: NSPredicate(format: "label != %@ AND label CONTAINS ' 15, '", today),
                                  evaluatedWith: dateButton)
        wait(for: [changed], timeout: 5)
        let edited = dateButton.label
        add(screenshot(app, name: "med-date-edited"))

        // Kept: leave the page and come back.
        app.buttons["med-close"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 3))
        openMeds(app)
        XCTAssertEqual(app.datePickers["med-last-time"].buttons.element(boundBy: 1).label, edited)
        XCTAssertEqual(element(app, "med-last-dose").label, "40 mg")

        // A dose recorded now is the most recent; deleting it shows the edited one again.
        app.buttons["med-50"].tap()
        XCTAssertEqual(element(app, "med-last-dose").label, "50 mg")
        XCTAssertEqual(app.datePickers["med-last-time"].buttons.element(boundBy: 1).label, today)
        app.buttons["med-last-delete"].tap()
        app.buttons["Delete Entry"].tap()
        let back = expectation(for: NSPredicate(format: "label == %@", edited),
                               evaluatedWith: app.datePickers["med-last-time"].buttons.element(boundBy: 1))
        wait(for: [back], timeout: 3)
        XCTAssertEqual(element(app, "med-last-dose").label, "40 mg")
    }
}
