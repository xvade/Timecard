import XCTest

/// The Home screen's layout: a compact header, search in the top bar, three
/// buttons to a row, no scrolling, and a bottom row of back / home / more.
final class HomeLayoutUITests: XCTestCase {
    private func launchOnHome(seed: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        if let seed { app.launchEnvironment["UITEST_SEED"] = seed }
        app.launch()
        app.swipeRight()    // History → Home
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10), "Home should be showing")
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    func testThreeButtonsPerRowAboveABottomRowOfBackHomeMore() throws {
        let app = launchOnHome()
        add(screenshot(app, name: "home-root"))

        // The seed root: Work, Personal, Quick, Overnight (+ nothing else).
        let work = element(app, "folder-Work").frame
        let personal = element(app, "folder-Personal").frame
        let quick = element(app, "timer-Quick").frame
        let overnight = element(app, "timer-Overnight").frame
        XCTAssertEqual(work.minY, personal.minY, accuracy: 1, "first three items share a row")
        XCTAssertEqual(work.minY, quick.minY, accuracy: 1)
        XCTAssertLessThan(work.minX, personal.minX)
        XCTAssertLessThan(personal.minX, quick.minX)
        XCTAssertGreaterThan(overnight.minY, work.maxY, "the fourth starts the next row")
        XCTAssertEqual(overnight.minX, work.minX, accuracy: 1)

        // Bottom row: back (left), home (center), more (right), the same size
        // as the other buttons.
        let back = app.buttons["nav-back"].frame
        let home = app.buttons["nav-home"].frame
        let more = app.buttons["nav-more"].frame
        XCTAssertEqual(back.minY, home.minY, accuracy: 1)
        XCTAssertEqual(home.minY, more.minY, accuracy: 1)
        XCTAssertEqual(back.minX, work.minX, accuracy: 1)
        XCTAssertEqual(home.minX, personal.minX, accuracy: 1)
        XCTAssertEqual(more.minX, quick.minX, accuracy: 1)
        XCTAssertEqual(back.size.width, work.size.width, accuracy: 1)
        XCTAssertEqual(back.size.height, work.size.height, accuracy: 1)
        XCTAssertGreaterThan(back.minY, overnight.maxY)
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(back.maxY, window.maxY - 60, "the navigation row sits at the bottom of the screen")

        // Nothing to undo, nowhere to go home to, nothing more to show.
        XCTAssertFalse(app.buttons["nav-back"].isEnabled)
        XCTAssertFalse(app.buttons["nav-home"].isEnabled)
        XCTAssertFalse(app.buttons["nav-more"].isEnabled)

        // Gone: the stop button and (inside a folder) the path bar. (That the
        // search field has taken the title's place is checked in its own test.)
        XCTAssertFalse(app.buttons["Stop Current Timer"].exists)
        element(app, "folder-Work").tap()
        XCTAssertTrue(element(app, "timer-Focus").waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["Work"].exists, "no path indicator inside a folder")
        add(screenshot(app, name: "home-inside-work"))
        XCTAssertTrue(app.buttons["nav-back"].isEnabled)
        app.buttons["nav-back"].tap()
        XCTAssertTrue(element(app, "folder-Work").waitForExistence(timeout: 2))
    }

    func testHeaderShowsTheRunningTimersPathOnOneLine() throws {
        let app = launchOnHome()
        let path = element(app, "running-timer-path")
        XCTAssertTrue(path.waitForExistence(timeout: 3))
        XCTAssertEqual(path.label, "Personal › Reading")
        XCTAssertFalse(app.staticTexts["Reading"].exists, "the leaf is no longer a separate, larger line")
    }

    func testSearchFieldSitsInTheTopBarAndFiltersTheGrid() throws {
        let app = launchOnHome()
        let field = app.textFields["search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        let edit = app.buttons["Edit"].frame
        XCTAssertEqual(field.frame.midY, edit.midY, accuracy: 12, "the search field is in the top bar, beside Edit")
        XCTAssertEqual(field.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 40, "…in the middle")

        field.tap()
        field.typeText("Foc")
        XCTAssertTrue(element(app, "timer-Focus").waitForExistence(timeout: 3), "results come from every folder")
        XCTAssertFalse(element(app, "folder-Work").exists)
        add(screenshot(app, name: "home-search"))

        // Back, with nothing else to undo, leaves the search.
        app.buttons["nav-back"].tap()
        XCTAssertTrue(element(app, "folder-Work").waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "Search timers", "the field is empty again (showing its placeholder)")
    }

    func testMorePagesThroughAFolderAndWrapsAndBackRetraces() throws {
        let app = launchOnHome(seed: "crowdedRoot")
        let first = element(app, "timer-Timer 01")
        let solo = element(app, "folder-Solo")
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        XCTAssertFalse(solo.exists, "31 items don't fit on one page")
        let more = app.buttons["nav-more"]
        XCTAssertTrue(more.isEnabled)
        XCTAssertEqual(app.scrollViews.count, 0, "the grid does not scroll")

        var taps = 0
        while !solo.exists && taps < 6 {
            more.tap()
            taps += 1
        }
        XCTAssertTrue(solo.exists, "the last item is on the last page")
        XCTAssertFalse(first.exists)
        add(screenshot(app, name: "home-last-page"))

        more.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 2), "more wraps to the first page after the last")

        app.buttons["nav-back"].tap()
        XCTAssertTrue(solo.waitForExistence(timeout: 2), "back undoes the page turn")
        app.buttons["nav-home"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 2), "home is the first page of the root")
        XCTAssertFalse(app.buttons["nav-back"].isEnabled, "…with nothing left to undo")
    }

    /// The app always opens to Home, whatever page it was left on.
    func testReopeningTheAppShowsHome() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        // UI tests start on History.
        XCTAssertTrue(app.descendants(matching: .any)["event-Focus"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Edit"].isHittable, "reopened on Home, not History")
        XCTAssertTrue(element(app, "folder-Work").isHittable)
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
