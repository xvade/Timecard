import XCTest

/// The mood page sits to the left of Home, focus on its left half and mood on
/// its right: each tap records a rating (confirmed by a haptic and a 2-second
/// highlight).
final class MoodUITests: XCTestCase {
    func testSwipeToMoodAndRecordARating() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()

        // UI tests launch on History: History → Home → Mood.
        app.swipeRight()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10), "should be on Home")
        app.swipeRight()

        for value in -5...5 {
            XCTAssertTrue(app.buttons["mood-\(value)"].waitForExistence(timeout: 3),
                          "mood button \(value) should be shown")
        }
        let pressed = app.buttons["mood--3"]
        pressed.tap()
        XCTAssertTrue(pressed.isSelected, "the pressed button is highlighted")
        XCTAssertFalse(app.buttons["mood-3"].isSelected)
        // The page deliberately shows nothing about past ratings.
        XCTAssertFalse(app.staticTexts["mood-last"].exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Last'")).firstMatch.exists)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "mood-after-tap"
        shot.lifetime = .keepAlways
        add(shot)

        // The highlight clears on its own after 2 seconds.
        let cleared = expectation(for: NSPredicate(format: "isSelected == false"), evaluatedWith: pressed)
        wait(for: [cleared], timeout: 5)
    }

    /// Focus is the left half of the page and mood the right, each with its
    /// own -5…5 buttons; a focus tap highlights only its own button.
    func testFocusIsTheLeftHalfAndRecordsSeparately() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        app.swipeRight()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10), "should be on Home")
        app.swipeRight()

        for value in -5...5 {
            XCTAssertTrue(app.buttons["focus-\(value)"].waitForExistence(timeout: 3),
                          "focus button \(value) should be shown")
        }
        let window = app.windows.firstMatch.frame
        for value in [-5, 0, 5] {
            let focus = app.buttons["focus-\(value)"].frame
            let mood = app.buttons["mood-\(value)"].frame
            XCTAssertLessThanOrEqual(focus.maxX, window.midX, "focus \(value) is in the left half")
            XCTAssertGreaterThanOrEqual(mood.minX, window.midX, "mood \(value) is in the right half")
            XCTAssertEqual(focus.minY, mood.minY, accuracy: 1, "the two scales line up")
            XCTAssertEqual(focus.width, mood.width, accuracy: 1)
        }
        XCTAssertLessThan(app.buttons["focus-5"].frame.minY, app.buttons["focus--5"].frame.minY, "5 at the top")

        let pressed = app.buttons["focus-4"]
        pressed.tap()
        XCTAssertTrue(pressed.isSelected, "the pressed focus button is highlighted")
        XCTAssertFalse(app.buttons["mood-4"].isSelected, "a focus tap is not a mood rating")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "focus-after-tap"
        shot.lifetime = .keepAlways
        add(shot)

        // Both halves can be rated one after the other.
        app.buttons["mood--1"].tap()
        XCTAssertTrue(app.buttons["mood--1"].isSelected)

        let cleared = expectation(for: NSPredicate(format: "isSelected == false"), evaluatedWith: pressed)
        wait(for: [cleared], timeout: 6)
    }

    /// Leaving the page or the app must drop the highlight at once, even while
    /// its timer is still running (stretched to 60s here), so coming back never
    /// shows the last rating.
    /// A rating that can't be written is said so, and the button doesn't
    /// light up as if it had been recorded.
    func testARatingThatCannotBeSavedIsReported() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_LOGS"] = "unwritable"
        app.launch()
        app.swipeRight()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10), "should be on Home")
        app.swipeRight()

        let mood = app.buttons["mood-3"]
        XCTAssertTrue(mood.waitForExistence(timeout: 3))
        mood.tap()
        let alert = app.alerts["Couldn't Save"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "That mood rating was not recorded.")).firstMatch.exists)
        alert.buttons["OK"].tap()
        XCTAssertFalse(mood.isSelected, "not shown as recorded")

        app.buttons["focus--2"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "That focus rating was not recorded.")).firstMatch.exists)
        alert.buttons["OK"].tap()
        XCTAssertFalse(app.buttons["focus--2"].isSelected)
    }

    func testHighlightClearsWhenLeavingPageOrApp() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_MOOD_HIGHLIGHT_SECONDS"] = "60"
        app.launch()
        app.swipeRight()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10))
        app.swipeRight()

        let button = app.buttons["mood-2"]
        XCTAssertTrue(button.waitForExistence(timeout: 3))
        button.tap()
        XCTAssertTrue(button.isSelected, "highlighted right after the press")

        // Swipe to Home and back.
        app.swipeLeft()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.swipeRight()
        XCTAssertTrue(button.waitForExistence(timeout: 3))
        XCTAssertFalse(button.isSelected, "swiping away clears the highlight")

        // Background the app and bring it back.
        button.tap()
        XCTAssertTrue(button.isSelected)
        XCUIDevice.shared.press(.home)
        app.activate()
        // The app always reopens on Home; go back to the mood page to look.
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5), "reopening shows Home")
        app.swipeRight()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isHittable, "back on the mood page")
        XCTAssertFalse(button.isSelected, "leaving the app clears the highlight")
    }
}
