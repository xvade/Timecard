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
        // A SwiftUI color well is a button to XCUITest; a row's is labelled "Color".
        let rowColorWells = app.buttons.matching(NSPredicate(format: "label == %@", "Color"))
        XCTAssertEqual(rowColorWells.count, 0, "the rows themselves have no color control")
        add(screenshot(app, name: "edit-inside-folder"))

        // At the top level it is the other way round: a color well on each row.
        app.buttons["Done"].tap()
        app.buttons["nav-home"].tap()
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["edit-timer-Quick"].waitForExistence(timeout: 3))
        XCTAssertEqual(rowColorWells.count, 4, "Work, Personal, Quick and Overnight each have one")
    }

    /// The data menu offers both exports: the folder of CSVs and the full JSON.
    func testDataMenuOffersCSVAndJSONExport() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        app.swipeRight()    // History → Home

        let menu = app.buttons["Data"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        XCTAssertTrue(app.buttons["Export…"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Export JSON…"].exists, "the full JSON export should be offered")
        XCTAssertTrue(app.buttons["Export JSON…"].isEnabled)
        add(screenshot(app, name: "data-menu"))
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

    /// Adding a nested path creates only that timer — not one per parent folder.
    func testAddingNestedPathCreatesOnlyTheLeafTimer() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        app.swipeRight()    // History → Home

        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()

        let field = app.textFields["Name or Folder/Name"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("Foo/Bar/Baz")
        app.buttons["Add"].tap()
        add(screenshot(app, name: "edit-after-nested-add"))

        XCTAssertTrue(app.descendants(matching: .any)["edit-folder-Foo"].waitForExistence(timeout: 3),
                      "the new path shows up as a Foo folder")
        XCTAssertFalse(app.descendants(matching: .any)["edit-timer-Foo"].exists,
                       "no stray timer named after the parent folder")

        app.buttons["Done"].tap()
        let foo = app.descendants(matching: .any)["folder-Foo"]
        XCTAssertTrue(foo.waitForExistence(timeout: 3))
        foo.tap()
        let bar = app.descendants(matching: .any)["folder-Bar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 3))
        XCTAssertFalse(app.descendants(matching: .any)["timer-Bar"].exists,
                       "no stray Foo/Bar timer")
        bar.tap()
        XCTAssertTrue(app.descendants(matching: .any)["timer-Baz"].waitForExistence(timeout: 3))
        add(screenshot(app, name: "home-inside-foo-bar"))
    }

    /// Adding inside a folder (where the field is pre-filled with "Work/") creates
    /// only the new timer — never a stray "Work" timer from the leftover prefix.
    func testAddingInsideFolderDoesNotCreateParentTimer() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        app.swipeRight()    // History → Home

        let work = app.descendants(matching: .any)["folder-Work"]
        XCTAssertTrue(work.waitForExistence(timeout: 10))
        work.tap()
        app.buttons["Edit"].tap()

        let field = app.textFields["Name or Folder/Name"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        // The field is pre-filled with just "Work/" — Add must not accept that
        // (it would normalize to a root timer named "Work").
        XCTAssertEqual(field.value as? String, "Work/")
        if app.buttons["Add"].isEnabled { app.buttons["Add"].tap() }
        field.tap()
        field.typeText("Bar")
        app.buttons["Add"].tap()
        field.tap()
        field.typeText("Baz\n")     // submit with Return too
        XCTAssertTrue(app.descendants(matching: .any)["edit-timer-Bar"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["edit-timer-Baz"].exists)
        add(screenshot(app, name: "edit-work-after-adds"))

        app.buttons["Done"].tap()
        app.buttons["Home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["folder-Work"].waitForExistence(timeout: 3))
        add(screenshot(app, name: "home-root-after-adds"))
        XCTAssertFalse(app.descendants(matching: .any)["timer-Work"].exists,
                       "adding inside Work must not create a root \"Work\" timer")
    }

    /// A timer is renamed when the edit is finished, not on every keystroke:
    /// backspacing `Work/Email` down to `Work/` must not turn it into a `Work`
    /// timer and whisk the row away mid-edit.
    func testRenamingATimerHappensWhenTheEditIsFinished() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        app.swipeRight()    // History → Home

        let work = app.descendants(matching: .any)["folder-Work"]
        XCTAssertTrue(work.waitForExistence(timeout: 10))
        work.tap()
        app.buttons["Edit"].tap()

        // The row's identifier follows the timer's actual name, so it also
        // shows that nothing has been renamed yet.
        let field = app.textFields["edit-timer-Email"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "Work/Email")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Email".count))
        XCTAssertEqual(field.value as? String, "Work/",
                       "half-way through the edit the timer is still Work/Email, in this folder")
        XCTAssertTrue(app.staticTexts["A folder already has this name."].exists,
                      "and Work/ can't be its name: that is the folder")
        add(screenshot(app, name: "edit-rename-midway"))

        field.typeText("Mail\n")
        let again = app.textFields["edit-timer-Mail"]
        XCTAssertTrue(again.waitForExistence(timeout: 3), "Return finishes the edit and renames the timer")
        XCTAssertFalse(field.exists)

        // A name another timer has is refused: the row says so, and goes back.
        again.tap()
        again.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Mail".count) + "Focus")
        XCTAssertTrue(app.staticTexts["Another timer already has this name."].waitForExistence(timeout: 3))
        again.typeText("\n")
        XCTAssertTrue(again.waitForExistence(timeout: 3))
        XCTAssertEqual(again.value as? String, "Work/Mail", "the refused name is dropped")

        // Done with the keyboard still up finishes the edit too.
        again.tap()
        again.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Mail".count) + "Post")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["timer-Post"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.descendants(matching: .any)["timer-Mail"].exists)
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
