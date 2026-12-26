import XCTest

/// Exercises editing a recorded run from the history timeline: tapping a block
/// enters edit mode (dim + draggable handles), and dragging the end handle
/// resizes the run.
final class HistoryEditUITests: XCTestCase {
    private func launchedApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        return app
    }

    func testTapBlockEntersEditModeAndDragResizes() throws {
        let app = launchedApp()

        let focus = app.descendants(matching: .any)["event-Focus"]
        XCTAssertTrue(focus.waitForExistence(timeout: 10), "Focus block should be visible")
        focus.tap()

        // Edit mode: the dim + the bright editing block appear.
        let editingBlock = app.descendants(matching: .any)["editing-block"]
        XCTAssertTrue(editingBlock.waitForExistence(timeout: 3), "tapping a block should enter edit mode")
        XCTAssertTrue(app.staticTexts["Work/Focus"].exists, "a selected block shows its full path")
        add(screenshot(app, name: "edit-mode"))

        let beforeHeight = editingBlock.frame.height
        let endHandle = app.descendants(matching: .any)["edit-handle-end"]
        XCTAssertTrue(endHandle.exists, "end handle should be present")

        // Drag the end handle far down. There's a 1-hour gap to the next run
        // ("Email"), so the run should grow into the gap but clamp at the
        // neighbor's start — i.e. grow a bit, not the full drag distance.
        let start = endHandle.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 300)))
        add(screenshot(app, name: "after-drag"))

        XCTAssertTrue(editingBlock.waitForExistence(timeout: 3))
        let afterHeight = editingBlock.frame.height
        XCTAssertGreaterThan(afterHeight, beforeHeight + 30,
                             "dragging the end handle down should make the run taller")
        XCTAssertLessThan(afterHeight, beforeHeight + 130,
                          "growth should clamp at the next run's start, not follow the full drag")

        // Tapping the dimmed area (a visible empty point above the block) leaves
        // edit mode. (The dim element itself spans the whole content, so its own
        // center is off-screen — tap a screen coordinate instead.)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28)).tap()
        XCTAssertFalse(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 2),
                       "tapping outside should exit edit mode")
    }

    /// Tapping a block a second time (while editing) opens its details popup,
    /// from which the run can be deleted.
    func testDetailsPopupDeletesRun() throws {
        let app = launchedApp()
        let focus = app.descendants(matching: .any)["event-Focus"]
        XCTAssertTrue(focus.waitForExistence(timeout: 10))
        focus.tap()                                   // enter edit mode

        let editingBlock = app.descendants(matching: .any)["editing-block"]
        XCTAssertTrue(editingBlock.waitForExistence(timeout: 3))
        editingBlock.tap()                            // tap again -> details popup

        let deleteButton = app.descendants(matching: .any)["delete-entry"]
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 3), "details popup should offer Delete")
        add(screenshot(app, name: "details-popup"))
        deleteButton.tap()

        XCTAssertFalse(app.descendants(matching: .any)["event-Focus"].waitForExistence(timeout: 3),
                       "deleting should remove the run from the timeline")
    }

    /// The details popup can reassign the run to a different timer.
    func testDetailsPopupReassignsTimer() throws {
        let app = launchedApp()
        let focus = app.descendants(matching: .any)["event-Focus"]
        XCTAssertTrue(focus.waitForExistence(timeout: 10))
        focus.tap()
        app.descendants(matching: .any)["editing-block"].tap()

        // The picker is the home-screen folder browser: open "Personal", then
        // pick "Errands".
        let personalFolder = app.descendants(matching: .any)["folder-Personal"]
        XCTAssertTrue(personalFolder.waitForExistence(timeout: 3), "popup should show folders to browse")
        add(screenshot(app, name: "timer-picker"))
        personalFolder.tap()

        let errands = app.descendants(matching: .any)["timer-Errands"]
        XCTAssertTrue(errands.waitForExistence(timeout: 3), "browsing into the folder should show its timers")
        errands.tap()

        // Reassign keeps the block in edit mode; leave edit mode so the run
        // re-renders under its new timer's name.
        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 3))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28)).tap()

        // The run now belongs to "Errands" and no longer to "Focus".
        XCTAssertTrue(app.descendants(matching: .any)["event-Errands"].waitForExistence(timeout: 3),
                      "the run should now show under the reassigned timer")
        XCTAssertFalse(app.descendants(matching: .any)["event-Focus"].exists,
                       "the run no longer belongs to the old timer")
    }

    /// The picker is laid out like Home: three columns of buttons the size of
    /// Home's, nothing that scrolls, and back / home / more in the bottom row.
    func testChangeTimerPickerIsLaidOutLikeHome() throws {
        let app = launchedApp()

        // Home's buttons, to compare with.
        app.swipeRight()
        let homeFolder = app.descendants(matching: .any)["folder-Personal"]
        XCTAssertTrue(homeFolder.waitForExistence(timeout: 10))
        let homeSize = homeFolder.frame.size
        app.swipeLeft()

        let focus = app.descendants(matching: .any)["event-Focus"]
        XCTAssertTrue(focus.waitForExistence(timeout: 10))
        focus.tap()
        app.descendants(matching: .any)["editing-block"].tap()

        let folder = app.descendants(matching: .any)["folder-Personal"]
        XCTAssertTrue(folder.waitForExistence(timeout: 3))
        add(screenshot(app, name: "timer-picker-top"))
        let back = app.buttons["nav-back"], home = app.buttons["nav-home"], more = app.buttons["nav-more"]
        XCTAssertTrue(back.exists && home.exists && more.exists, "the bottom row is back / home / more")
        // Nothing in the picker scrolls: dragging on the grid moves nothing.
        let frameBefore = folder.frame
        let grip = folder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: -120)))
        XCTAssertEqual(folder.frame, frameBefore, "the grid doesn't scroll")
        XCTAssertTrue(back.exists && home.exists && more.exists)

        // Same size boxes: as wide as Home's, and the same height as far as
        // the space allows (rows share the height, never under 52 points).
        XCTAssertEqual(folder.frame.width, homeSize.width, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(folder.frame.height, 51.5)
        XCTAssertEqual(folder.frame.height, homeSize.height, accuracy: 8)
        for button in [back, home, more] {
            XCTAssertEqual(button.frame.width, folder.frame.width, accuracy: 0.5)
            XCTAssertEqual(button.frame.height, folder.frame.height, accuracy: 0.5)
            XCTAssertGreaterThan(button.frame.minY, folder.frame.maxY, "the three buttons are the bottom row")
        }
        XCTAssertLessThan(back.frame.minX, home.frame.minX)
        XCTAssertLessThan(home.frame.minX, more.frame.minX)
        XCTAssertLessThan(more.frame.maxY, app.descendants(matching: .any)["delete-entry"].frame.minY,
                          "the grid sits above Delete")
        XCTAssertFalse(back.isEnabled, "nothing to go back to at the top")
        XCTAssertFalse(home.isEnabled)

        // Into a folder and back out, by back and by home.
        folder.tap()
        let errands = app.descendants(matching: .any)["timer-Errands"]
        XCTAssertTrue(errands.waitForExistence(timeout: 3))
        XCTAssertFalse(folder.exists)
        add(screenshot(app, name: "timer-picker-folder"))
        XCTAssertTrue(back.isEnabled)
        back.tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 3), "back returns to the top")
        folder.tap()
        XCTAssertTrue(errands.waitForExistence(timeout: 3))
        home.tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 3), "home returns to the top")
        XCTAssertTrue(app.descendants(matching: .any)["delete-entry"].exists,
                      "browsing assigns nothing: the popup is still open")
    }

    /// More timers than fit are on further pages, reached with the more button;
    /// a timer picked from a later page is assigned.
    func testChangeTimerPickerPagesWithMore() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launchEnvironment["UITEST_SEED"] = "crowdedRoot"
        app.launch()
        app.swipeRight()
        let first = app.descendants(matching: .any)["timer-Timer 01"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()                         // something to edit: Timer 01 is running
        app.swipeLeft()
        openPickerForTheRunningRun(app)

        XCTAssertTrue(first.waitForExistence(timeout: 3))
        let more = app.buttons["nav-more"]
        XCTAssertTrue(more.isEnabled, "31 items don't fit on one page")
        XCTAssertTrue((more.value as? String ?? "").hasPrefix("Page 1 of "), "\(String(describing: more.value))")
        XCTAssertFalse(app.descendants(matching: .any)["folder-Solo"].exists, "the last item is on a later page")
        add(screenshot(app, name: "timer-picker-page-1"))

        // Page through to the last item, the folder "Solo".
        let solo = app.descendants(matching: .any)["folder-Solo"]
        for _ in 0..<6 where !solo.exists { more.tap() }
        XCTAssertTrue(solo.exists, "more reaches the later pages")
        XCTAssertFalse(first.exists)
        add(screenshot(app, name: "timer-picker-last-page"))
        solo.tap()
        let only = app.descendants(matching: .any)["timer-Only"]
        XCTAssertTrue(only.waitForExistence(timeout: 3))
        only.tap()

        // The running timer is now Solo/Only.
        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 3))
        app.swipeRight()
        let running = app.descendants(matching: .any)["running-timer-path"]
        XCTAssertTrue(running.waitForExistence(timeout: 3))
        XCTAssertEqual(running.label, "Solo › Only")
    }

    /// Opens the details popup of the running run: a tap below the "now" line
    /// selects it, and a tap on its start handle opens the popup.
    private func openPickerForTheRunningRun(_ app: XCUIApplication) {
        let timeline = app.scrollViews.firstMatch
        XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 3))
        app.descendants(matching: .any)["edit-handle-start"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["delete-entry"].waitForExistence(timeout: 3))
    }

    /// Zooming in far enough makes a 1-minute run a comfortable target to select
    /// and delete (it's far too short to interact with at the default density).
    func testZoomInToSelectAndDeleteTinyRun() throws {
        let app = launchedApp()
        let quick = app.descendants(matching: .any)["event-Quick"]
        XCTAssertTrue(quick.waitForExistence(timeout: 10), "the 1-minute run should exist")

        // Zoom way in, centered on the tiny run, until it's tall enough to tap.
        for _ in 0..<3 { quick.pinch(withScale: 5, velocity: 4) }
        add(screenshot(app, name: "zoomed-tiny-run"))
        XCTAssertGreaterThan(quick.frame.height, 24, "after zooming, the 1-min run should be a real target")

        quick.tap()                                              // select -> edit mode
        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 3))

        // The block is short enough that its handles cover it, so the handle is
        // what's on top; tapping it (a tap, not a drag) opens the details popup.
        app.descendants(matching: .any)["edit-handle-start"].tap()
        let deleteButton = app.descendants(matching: .any)["delete-entry"]
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 3), "details popup should be reachable on a tiny block")
        deleteButton.tap()

        XCTAssertFalse(app.descendants(matching: .any)["event-Quick"].waitForExistence(timeout: 3),
                       "the 1-minute run should be deleted")
    }

    /// Tapping a bounded blank gap creates a run filling it and opens it for
    /// editing, without disturbing the existing runs.
    func testTapGapCreatesAndEditsBlock() throws {
        let app = launchedApp()
        let focus = app.descendants(matching: .any)["event-Focus"]
        XCTAssertTrue(focus.waitForExistence(timeout: 10))
        let f = focus.frame

        // Tap just below Focus — the blank gap before the next run ("Email").
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: f.midX, dy: f.maxY + 20))
            .tap()

        let editingBlock = app.descendants(matching: .any)["editing-block"]
        XCTAssertTrue(editingBlock.waitForExistence(timeout: 3),
                      "tapping a gap should create a block and enter edit mode")
        add(screenshot(app, name: "gap-filled"))
        // The new block is being edited; the existing Focus run is untouched.
        XCTAssertTrue(app.descendants(matching: .any)["event-Focus"].exists,
                      "the gap-fill is a new run, not the tapped neighbor")
        // It takes the timer of the run *after* the gap (Email), not before (Focus).
        XCTAssertTrue(app.staticTexts["Work/Email"].waitForExistence(timeout: 3),
                      "the new block is labeled with the following run's timer")
        XCTAssertFalse(app.staticTexts["Work/Focus"].exists)
    }

    /// The future (below "now") is never filled with a new run. While a timer
    /// runs, a tap there opens that run for editing (covered in
    /// `HistoryRunningEditUITests`); with nothing running it does nothing.
    func testTapFutureWithNothingRunningDoesNothing() throws {
        let app = launchedApp()
        let reading = app.descendants(matching: .any)["event-Reading"]   // the active run, ends at "now"
        XCTAssertTrue(reading.waitForExistence(timeout: 10))
        let r = reading.frame

        // Stop the timer: delete the running run from its details popup.
        reading.tap()
        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 3))
        app.descendants(matching: .any)["edit-handle-start"].tap()
        let deleteButton = app.descendants(matching: .any)["delete-entry"]
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 3))
        deleteButton.tap()
        XCTAssertFalse(reading.waitForExistence(timeout: 3), "the timer is stopped")
        XCTAssertFalse(app.descendants(matching: .any)["editing-block"].exists)

        // Below where the running block ended, which was the "now" line.
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: r.midX, dy: r.maxY + 40))
            .tap()

        XCTAssertFalse(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 2),
                       "the future is not fillable, and there is no running run to open")
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
