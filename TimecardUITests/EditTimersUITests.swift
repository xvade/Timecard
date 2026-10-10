import XCTest

/// Verifies that the Edit screen is scoped to the folder you were browsing:
/// it lists that folder's immediate children (subfolders + direct timers) and
/// not the timers nested inside its subfolders.
final class EditTimersUITests: XCTestCase {
    func testEditIsScopedToCurrentFolder() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()

        // UI tests launch on History; swipe back to the Home screen.
        app.swipeRight()

        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "Home should offer Edit")
        edit.tap()

        // Seed root holds folders Work & Personal plus the root timer "Quick".
        XCTAssertTrue(app.descendants(matching: .any)["edit-folder-Work"].waitForExistence(timeout: 3),
                      "root Edit should list the Work folder as a row")
        XCTAssertTrue(app.descendants(matching: .any)["edit-folder-Personal"].exists,
                      "root Edit should list the Personal folder as a row")
        XCTAssertTrue(app.descendants(matching: .any)["edit-timer-Quick"].exists,
                      "root Edit should list the root-level timer")
        add(screenshot(app, name: "edit-root-scope"))

        // Timers nested inside those folders are NOT shown here — reordering them
        // happens by opening the folder on Home and tapping Edit there.
        XCTAssertFalse(app.descendants(matching: .any)["edit-timer-Focus"].exists,
                       "a timer inside Work shouldn't appear in the root Edit list")
        XCTAssertFalse(app.descendants(matching: .any)["edit-timer-Reading"].exists,
                       "a timer inside Personal shouldn't appear in the root Edit list")
    }

    /// Inside a folder, color is inherited: a single "folder color" control edits
    /// the whole folder's color, and the timer rows are read-only.
    func testInsideFolderOffersOneInheritedColorControl() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        app.swipeRight()    // History → Home

        // Drill into the Work folder, then Edit it.
        let work = app.descendants(matching: .any)["folder-Work"]
        XCTAssertTrue(work.waitForExistence(timeout: 10))
        work.tap()
        app.buttons["Edit"].tap()

        // One editable control for the whole folder's color…
        XCTAssertTrue(app.descendants(matching: .any)["edit-group-color-Work"].waitForExistence(timeout: 3),
                      "inside a folder there should be a single folder-color control")
        // …and the folder's timers are listed (their color inherited, read-only).
        XCTAssertTrue(app.descendants(matching: .any)["edit-timer-Email"].exists,
                      "the folder's timers are shown")
        add(screenshot(app, name: "edit-inside-folder"))
    }

    /// Adding a timer at a path that already exists is blocked with a message;
    /// the same leaf in a new path is fine.
    func testAddingDuplicatePathIsBlocked() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        app.swipeRight()    // History → Home

        let work = app.descendants(matching: .any)["folder-Work"]
        XCTAssertTrue(work.waitForExistence(timeout: 10))
        work.tap()
        app.buttons["Edit"].tap()

        // The add field is pre-filled with "Work/"; "Work/Focus" already exists.
        let field = app.textFields["Name or Folder/Name"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("Focus")

        let addButton = app.buttons["Add"]
        XCTAssertFalse(addButton.isEnabled, "Add is disabled for an existing path")
        XCTAssertTrue(app.staticTexts["A timer named “Work/Focus” already exists."].exists)
        add(screenshot(app, name: "edit-duplicate-blocked"))

        field.typeText(" 2")
        XCTAssertTrue(addButton.isEnabled, "a new path can be added")
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
