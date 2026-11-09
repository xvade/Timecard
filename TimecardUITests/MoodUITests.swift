import XCTest

/// The mood page sits to the left of Home: each tap records a rating
/// (confirmed by a haptic only).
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
        app.buttons["mood--3"].tap()
        // The page deliberately shows nothing about past ratings.
        XCTAssertFalse(app.staticTexts["mood-last"].exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Last'")).firstMatch.exists)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "mood-after-tap"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
