import XCTest

/// The mood page sits to the left of Home: each tap records a rating and
/// confirms it.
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
        let last = app.staticTexts["mood-last"]
        XCTAssertEqual(last.label, "Tap how you feel right now.", "a fresh (test) log has no ratings")

        app.buttons["mood--3"].tap()
        XCTAssertTrue(last.label.hasPrefix("Last: -3 · "), "tapping records and confirms: \(last.label)")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "mood-after-tap"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
