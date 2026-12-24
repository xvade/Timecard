import XCTest

/// Opening a folder from the home grid must show its contents straight away,
/// whichever page of the grid it was opened from, and keep doing so after the
/// app has been left and reopened.
final class FolderBrowserUITests: XCTestCase {
    private func launchCrowded() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_SEED"] = "crowdedRoot"
        app.launch()
        app.swipeRight()    // History → Home
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10), "Home should be showing")
        return app
    }

    /// Pages forward with the more button until `element` is on screen.
    private func pageForward(_ app: XCUIApplication, until element: XCUIElement) -> Int {
        var pages = 0
        while !(element.exists && element.isHittable) && pages < 6 {
            app.buttons["nav-more"].tap()
            pages += 1
        }
        return pages
    }

    /// Guards the report that a folder holding a single timer sometimes opened
    /// blank on the phone (never reproduced in the simulator). The "Solo" folder
    /// is the last item of a root too long for one page.
    func testSingleTimerFolderShowsItsTimerWhenOpenedFromALaterPage() throws {
        let app = launchCrowded()

        let solo = app.descendants(matching: .any)["folder-Solo"]
        XCTAssertFalse(solo.exists, "the root should need more than one page to reach the folder")
        XCTAssertGreaterThan(pageForward(app, until: solo), 0)
        XCTAssertTrue(solo.isHittable, "paging forward should reveal the Solo folder")
        solo.tap()

        let only = app.descendants(matching: .any)["timer-Only"]
        XCTAssertTrue(only.waitForExistence(timeout: 2), "the folder's single timer should be shown")
        XCTAssertTrue(only.isHittable)
        add(screenshot(app, name: "single-timer-folder"))

        // Back returns to the page the folder was opened from…
        app.buttons["nav-back"].tap()
        XCTAssertTrue(solo.waitForExistence(timeout: 2), "back should return to the page with the folder")
        // …and home to the first page of the root.
        app.buttons["nav-home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["timer-Timer 01"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.descendants(matching: .any)["timer-Timer 01"].isHittable,
                      "home should show the first page of the root")
        add(screenshot(app, name: "root-after-return"))
    }

    /// Leaving the app and coming back must leave the grid intact. With the
    /// lazy, scrolling grid this failed: after reopening, the cells were still
    /// drawn in the simulator but were gone from the accessibility tree (so
    /// VoiceOver and this test couldn't find them). Whether that same breakage
    /// is what showed as a blank folder on the phone is not confirmed.
    func testSingleTimerFolderSurvivesLeavingAndReopeningTheApp() throws {
        let app = launchCrowded()

        let solo = app.descendants(matching: .any)["folder-Solo"]
        let only = app.descendants(matching: .any)["timer-Only"]
        for visit in 1...3 {
            _ = pageForward(app, until: solo)
            XCTAssertTrue(solo.exists && solo.isHittable, "visit \(visit): the Solo folder should be reachable")
            solo.tap()
            XCTAssertTrue(only.waitForExistence(timeout: 2), "visit \(visit): the folder's timer should be shown")
            XCTAssertTrue(only.isHittable, "visit \(visit): …and be on screen")
            add(screenshot(app, name: "reopened-folder-visit-\(visit)"))

            // Leave from inside the folder; coming back starts at the root.
            XCUIDevice.shared.press(.home)
            sleep(2)
            app.activate()
            XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.descendants(matching: .any)["timer-Timer 01"].waitForExistence(timeout: 3),
                          "visit \(visit): reopening should show the first page of the root")
        }
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
