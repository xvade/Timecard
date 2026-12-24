import XCTest

/// Opening a folder from the home grid must show its contents straight away,
/// wherever the grid happened to be scrolled to.
final class FolderBrowserUITests: XCTestCase {
    /// Guards the report that a folder holding a single timer sometimes opened
    /// blank on the phone. That was never reproduced in the simulator (this test
    /// passed before the change too); it pins down the intended behavior in the
    /// likeliest setup — the folder opened from the bottom of a scrolled root —
    /// now that every folder gets its own scroll view and an eager grid.
    func testSingleTimerFolderShowsItsTimerWhenOpenedFromScrolledGrid() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_SEED"] = "crowdedRoot"
        app.launch()
        app.swipeRight()    // History → Home

        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10), "Home should be showing")

        // The "Solo" folder is the last item of a root long enough to scroll.
        let solo = app.descendants(matching: .any)["folder-Solo"]
        var swipes = 0
        while !(solo.exists && solo.isHittable) && swipes < 10 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertGreaterThan(swipes, 0, "the root should need scrolling to reach the folder")
        XCTAssertTrue(solo.isHittable, "scrolling down should reveal the Solo folder")
        solo.tap()

        let only = app.descendants(matching: .any)["timer-Only"]
        XCTAssertTrue(only.waitForExistence(timeout: 2), "the folder's single timer should be shown")
        XCTAssertTrue(only.isHittable, "…and be on screen, not scrolled out of view")
        add(screenshot(app, name: "single-timer-folder"))

        // Going back shows the root from its top again.
        app.buttons["Home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["timer-Timer 01"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.descendants(matching: .any)["timer-Timer 01"].isHittable,
                      "returning to the root should start at its top")
        add(screenshot(app, name: "root-after-return"))
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
