import XCTest

/// The and-or tree on screen: picking through an "and" node on Home, and
/// editing the tree in the Edit sheet. Uses the `andTree` seed: `School` asks
/// for a class and then an activity, `Projects` is a folder of folders, `Lunch`
/// is a plain timer.
final class AndTreeUITests: XCTestCase {
    private func launchOnHome() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_SEED"] = "andTree"
        app.launch()
        app.swipeRight()    // History → Home
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10), "Home should be showing")
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }

    /// Tapping an "and" node goes straight to its first choice, then the next;
    /// the timer for the combination starts after the last one, and the grid is
    /// back where the node was tapped.
    func testPickingThroughAnAndNodeStartsTheCombination() throws {
        let app = launchOnHome()
        XCTAssertTrue(element(app, "folder-School").waitForExistence(timeout: 5))
        add(screenshot(app, name: "and-root"))

        element(app, "folder-School").tap()
        XCTAssertTrue(element(app, "choice-CSE 312").waitForExistence(timeout: 3),
                      "the first choice (the classes) is offered at once")
        XCTAssertTrue(element(app, "choice-MATH 126").exists)
        XCTAssertFalse(element(app, "choice-lecture").exists, "the second choice comes after the first")
        XCTAssertLessThan(element(app, "choice-CSE 312").frame.minX, element(app, "choice-MATH 126").frame.minX,
                          "leftmost child first")
        XCTAssertFalse(element(app, "running-timer-path").exists, "nothing runs until the last choice")
        add(screenshot(app, name: "and-first-choice"))

        element(app, "choice-MATH 126").tap()
        XCTAssertTrue(element(app, "choice-lecture").waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "choice-homework").exists)
        XCTAssertTrue(element(app, "choice-exam").exists)
        XCTAssertFalse(element(app, "choice-MATH 126").exists)
        add(screenshot(app, name: "and-second-choice"))

        // Back undoes the last choice; then choose differently.
        app.buttons["nav-back"].tap()
        XCTAssertTrue(element(app, "choice-CSE 312").waitForExistence(timeout: 3))
        element(app, "choice-CSE 312").tap()
        XCTAssertTrue(element(app, "choice-homework").waitForExistence(timeout: 3))
        element(app, "choice-homework").tap()

        // The combination runs, and the grid is back at the top.
        let running = element(app, "running-timer-path")
        XCTAssertTrue(running.waitForExistence(timeout: 3))
        XCTAssertEqual(running.label, "School › CSE 312 › homework")
        XCTAssertTrue(element(app, "folder-School").waitForExistence(timeout: 3),
                      "after the last choice the grid returns to where School was tapped")
        XCTAssertFalse(app.buttons["nav-back"].isEnabled)
        add(screenshot(app, name: "and-running"))

        // The options it was made of are marked on the way through again, and
        // a different pair is a different timer.
        element(app, "folder-School").tap()
        XCTAssertTrue(element(app, "choice-CSE 312").waitForExistence(timeout: 3))
        add(screenshot(app, name: "and-first-choice-while-running"))
        element(app, "choice-CSE 312").tap()
        element(app, "choice-lecture").tap()
        XCTAssertTrue(running.waitForExistence(timeout: 3))
        XCTAssertEqual(running.label, "School › CSE 312 › lecture")

        // Both now exist as timers: search finds them.
        app.textFields["search-field"].tap()
        app.textFields["search-field"].typeText("CSE")
        XCTAssertTrue(element(app, "timer-lecture").waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "timer-homework").exists)
        add(screenshot(app, name: "and-search"))
    }

    /// History's Change Timer picker goes through an "and" node the way Home
    /// does: the class, then the activity, and the run is given to that
    /// combination's timer (made on the spot if it didn't exist).
    func testARunIsGivenToATimerPickedThroughAnAndNode() throws {
        let app = launchOnHome()
        XCTAssertTrue(element(app, "timer-Lunch").waitForExistence(timeout: 5))
        element(app, "timer-Lunch").tap()      // something to edit: Lunch is running
        app.swipeLeft()                        // Home → History

        // Select the running run (a tap below the "now" line) and open its popup.
        let timeline = app.scrollViews.firstMatch
        XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        XCTAssertTrue(element(app, "editing-block").waitForExistence(timeout: 3))
        element(app, "edit-handle-start").tap()
        XCTAssertTrue(element(app, "delete-entry").waitForExistence(timeout: 3))

        XCTAssertTrue(element(app, "folder-School").waitForExistence(timeout: 3))
        element(app, "folder-School").tap()
        XCTAssertTrue(element(app, "choice-MATH 126").waitForExistence(timeout: 3),
                      "the first choice (the classes) is offered")
        XCTAssertFalse(element(app, "choice-exam").exists)
        add(screenshot(app, name: "picker-and-first-choice"))
        element(app, "choice-MATH 126").tap()
        XCTAssertTrue(element(app, "choice-exam").waitForExistence(timeout: 3), "then the activities")
        app.buttons["nav-back"].tap()
        XCTAssertTrue(element(app, "choice-MATH 126").waitForExistence(timeout: 3), "back undoes a choice")
        element(app, "choice-MATH 126").tap()
        element(app, "choice-exam").tap()

        // The popup closes and the running run is now that combination.
        XCTAssertFalse(element(app, "delete-entry").waitForExistence(timeout: 2))
        XCTAssertTrue(element(app, "editing-block").waitForExistence(timeout: 3))
        app.swipeRight()
        let running = element(app, "running-timer-path")
        XCTAssertTrue(running.waitForExistence(timeout: 3))
        XCTAssertEqual(running.label, "School › MATH 126 › exam")
    }

    /// A plain folder and a plain timer behave as they always did.
    func testOrNodesAndPlainTimersAreUnchanged() throws {
        let app = launchOnHome()
        element(app, "folder-Projects").tap()
        XCTAssertTrue(element(app, "folder-Alpha").waitForExistence(timeout: 3))
        element(app, "folder-Alpha").tap()
        XCTAssertTrue(element(app, "timer-design").waitForExistence(timeout: 3))
        element(app, "timer-design").tap()
        let running = element(app, "running-timer-path")
        XCTAssertTrue(running.waitForExistence(timeout: 3))
        XCTAssertEqual(running.label, "Projects › Alpha › design")
        XCTAssertTrue(element(app, "timer-design").exists, "starting a plain timer doesn't leave its folder")
    }

    /// Edit opens on the choice that is on screen; an option added there is
    /// offered at once.
    func testAddingAnOptionToAChoice() throws {
        let app = launchOnHome()
        element(app, "folder-School").tap()
        XCTAssertTrue(element(app, "choice-CSE 312").waitForExistence(timeout: 3))
        app.buttons["Edit"].tap()

        XCTAssertTrue(element(app, "edit-option-CSE 312").waitForExistence(timeout: 3),
                      "the editor lists the options of the choice being shown")
        XCTAssertTrue(element(app, "edit-option-MATH 126").exists)
        let field = app.textFields["Option name"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("CSE 333")
        app.buttons["Add Option"].tap()
        XCTAssertTrue(element(app, "edit-option-CSE 333").waitForExistence(timeout: 3))
        add(screenshot(app, name: "edit-options"))

        app.buttons["Done"].tap()
        XCTAssertTrue(element(app, "choice-CSE 333").waitForExistence(timeout: 3))
    }

    /// The "and" node's own page lists its choices and the timers made so far.
    func testAndNodePageListsItsChoicesAndMadeTimers() throws {
        let app = launchOnHome()
        element(app, "folder-School").tap()
        element(app, "choice-CSE 312").tap()
        element(app, "choice-exam").tap()
        XCTAssertTrue(element(app, "running-timer-path").waitForExistence(timeout: 3))

        app.buttons["Edit"].tap()      // at the top level
        let school = element(app, "edit-folder-School").firstMatch
        XCTAssertTrue(school.waitForExistence(timeout: 3))
        school.tap()
        XCTAssertTrue(element(app, "edit-folder-class").waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "edit-folder-activity").exists)
        XCTAssertLessThan(element(app, "edit-folder-class").firstMatch.frame.minY,
                          element(app, "edit-folder-activity").firstMatch.frame.minY)
        XCTAssertTrue(element(app, "edit-made-exam").exists, "the combination picked above is listed")
        XCTAssertTrue(element(app, "edit-node-kind").exists)
        add(screenshot(app, name: "edit-and-node"))
    }

    /// Another list changes what a complete pick is, so adding one to a folder
    /// that already has timers asks first.
    func testAddingAListToAFolderWithTimersAsksFirst() throws {
        let app = launchOnHome()
        element(app, "folder-School").tap()
        element(app, "choice-CSE 312").tap()
        element(app, "choice-exam").tap()
        XCTAssertTrue(element(app, "running-timer-path").waitForExistence(timeout: 3))

        app.buttons["Edit"].tap()
        let school = element(app, "edit-folder-School").firstMatch
        XCTAssertTrue(school.waitForExistence(timeout: 3))
        school.tap()
        XCTAssertTrue(element(app, "edit-made-exam").waitForExistence(timeout: 3))

        let field = app.textFields["List name"]
        if !field.exists || !field.isHittable { app.swipeUp() }
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("place")
        app.buttons["Add List"].firstMatch.tap()

        let alert = app.alerts["Add Another List?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "it asks before the made timers stop matching")
        add(screenshot(app, name: "edit-add-list-confirm"))
        alert.buttons["Cancel"].tap()
        XCTAssertFalse(element(app, "edit-folder-place").exists, "cancelling adds nothing")

        app.buttons["Add List"].firstMatch.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["Add List"].tap()
        XCTAssertTrue(element(app, "edit-folder-place").firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(element(app, "edit-made-exam").exists, "a two-pick timer no longer matches three lists")
        app.buttons["Done"].tap()
        XCTAssertFalse(element(app, "running-timer-path").exists, "its timer was stopped (and recorded)")
    }

    /// A folder of folders becomes "pick one from each" and keeps its timers.
    func testTurningAFolderOfFoldersIntoAnAndNode() throws {
        let app = launchOnHome()
        // Start one of its timers first: it must still be running afterwards.
        element(app, "folder-Projects").tap()
        element(app, "folder-Beta").tap()
        element(app, "timer-design").tap()
        app.buttons["nav-home"].tap()

        app.buttons["Edit"].tap()
        let projects = element(app, "edit-folder-Projects").firstMatch
        XCTAssertTrue(projects.waitForExistence(timeout: 3))
        projects.tap()
        let kind = element(app, "edit-node-kind")
        XCTAssertTrue(kind.waitForExistence(timeout: 3))
        kind.tap()
        let choice = app.buttons["Pick one from each"]
        XCTAssertTrue(choice.waitForExistence(timeout: 3))
        choice.tap()

        XCTAssertTrue(element(app, "edit-folder-Choice 1").waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "edit-folder-Choice 2").exists)
        add(screenshot(app, name: "edit-converted"))
        app.buttons["Done"].tap()

        let running = element(app, "running-timer-path")
        XCTAssertTrue(running.waitForExistence(timeout: 3))
        XCTAssertEqual(running.label, "Projects › Beta › design", "the running timer survives the change")

        // Now Projects asks for Alpha/Beta, then design/build.
        element(app, "folder-Projects").tap()
        XCTAssertTrue(element(app, "choice-Alpha").waitForExistence(timeout: 3))
        element(app, "choice-Alpha").tap()
        XCTAssertTrue(element(app, "choice-build").waitForExistence(timeout: 3))
        element(app, "choice-build").tap()
        XCTAssertTrue(running.waitForExistence(timeout: 3))
        XCTAssertEqual(running.label, "Projects › Alpha › build")
        add(screenshot(app, name: "and-converted-running"))
    }

    /// A folder can be made empty, opened, and filled.
    func testAddingAnEmptyFolder() throws {
        let app = launchOnHome()
        app.buttons["Edit"].tap()
        let field = app.textFields["Folder name"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        if !field.isHittable { app.swipeUp() }
        field.tap()
        field.typeText("Chores")
        app.buttons["Add Folder"].tap()
        XCTAssertTrue(element(app, "edit-folder-Chores").waitForExistence(timeout: 3))
        app.buttons["Done"].tap()

        XCTAssertTrue(element(app, "folder-Chores").waitForExistence(timeout: 3))
        element(app, "folder-Chores").tap()
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 3))
        add(screenshot(app, name: "empty-folder"))
    }
}
