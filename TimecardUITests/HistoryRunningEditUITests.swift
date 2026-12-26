import XCTest

/// Editing the *currently running* run from the history timeline: it can be
/// selected like any block, but only its start is draggable (its end is always
/// "now"), and deleting it stops the timer. Also covers that the timeline still
/// scrolls while in edit mode.
final class HistoryRunningEditUITests: XCTestCase {
    private func launchedApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        return app
    }

    /// The seed's running timer is "Reading" (started 20 min ago, ending at now).
    private func runningBlock(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["event-Reading"]
    }

    /// A point in the blank timeline a little below the running block, whose
    /// bottom edge is the "now" line.
    private func belowTheNowLine(_ runningBlock: XCUIElement) -> XCUICoordinate {
        runningBlock.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1))
            .withOffset(CGVector(dx: 0, dy: 30))
    }

    func testRunningTimerEntersEditModeWithOnlyStartHandle() throws {
        let app = launchedApp()

        let reading = runningBlock(app)
        XCTAssertTrue(reading.waitForExistence(timeout: 10), "the running block should be on the timeline")
        reading.tap()

        // Edit mode opens for the live run.
        let editingBlock = app.descendants(matching: .any)["editing-block"]
        XCTAssertTrue(editingBlock.waitForExistence(timeout: 3),
                      "tapping the running block should enter edit mode")
        add(screenshot(app, name: "running-edit-mode"))

        // Only the start is draggable — the end is pinned to "now".
        XCTAssertTrue(app.descendants(matching: .any)["edit-handle-start"].exists,
                      "the running run should have a start handle")
        XCTAssertFalse(app.descendants(matching: .any)["edit-handle-end"].exists,
                       "the running run should NOT have an end handle")
    }

    /// The empty space below the "now" line belongs to the running run: a tap
    /// there opens it for editing, the same as a tap on its block.
    func testTappingBelowTheNowLineEditsTheRunningTimer() throws {
        let app = launchedApp()
        let reading = runningBlock(app)
        XCTAssertTrue(reading.waitForExistence(timeout: 10))

        belowTheNowLine(reading).tap()
        let editingBlock = app.descendants(matching: .any)["editing-block"]
        XCTAssertTrue(editingBlock.waitForExistence(timeout: 3),
                      "a tap below the now line should open the running run for editing")
        XCTAssertTrue(editingBlock.label.contains("Personal/Reading"), "it is the running run (\(editingBlock.label))")
        XCTAssertTrue(app.descendants(matching: .any)["edit-handle-start"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["edit-handle-end"].exists)
        add(screenshot(app, name: "running-edit-from-below-now"))
    }

    /// Zoomed all the way out, the 20-minute running block is its real size,
    /// about five points: too thin to tap. The space below the now line still
    /// opens it.
    func testZoomedOutTheRunningBlockIsItsRealSizeAndIsEditedFromBelowTheNowLine() throws {
        let app = launchedApp()
        let reading = runningBlock(app)
        XCTAssertTrue(reading.waitForExistence(timeout: 10))

        let timeline = app.scrollViews.firstMatch
        for _ in 0..<4 { timeline.pinch(withScale: 0.3, velocity: -2.0) }
        XCTAssertTrue(reading.waitForExistence(timeout: 3), "the running block should still be on screen")
        XCTAssertLessThan(reading.frame.height, 12,
                          "the running block is drawn at its real length, not enlarged")
        add(screenshot(app, name: "running-block-zoomed-out"))

        belowTheNowLine(reading).tap()
        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 3),
                      "a tap below the now line should open the running run at the smallest zoom too")
        XCTAssertTrue(app.descendants(matching: .any)["edit-handle-start"].exists)
        add(screenshot(app, name: "running-block-zoomed-out-editing"))
    }

    /// The timeline keeps blank room below the end of today, so there is
    /// always somewhere below the now line to tap, however late it is. A tap
    /// in that room opens the running run too.
    func testTheRoomBelowTheEndOfTodayAlsoEditsTheRunningTimer() throws {
        let app = launchedApp()
        XCTAssertTrue(runningBlock(app).waitForExistence(timeout: 10))

        // Zoomed all the way out a day is shorter than the screen: scroll to
        // the very bottom of the timeline.
        let timeline = app.scrollViews.firstMatch
        for _ in 0..<4 { timeline.pinch(withScale: 0.3, velocity: -2.0) }
        timeline.swipeUp()
        timeline.swipeUp()
        add(screenshot(app, name: "room-below-today"))

        // The last points of the timeline are past the end of today.
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1))
            .withOffset(CGVector(dx: 0, dy: -40)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 3),
                      "a tap in the room below today should open the running run for editing")
        XCTAssertTrue(app.descendants(matching: .any)["edit-handle-start"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["edit-handle-end"].exists)
    }

    func testDeletingRunningTimerStopsIt() throws {
        let app = launchedApp()

        let reading = runningBlock(app)
        XCTAssertTrue(reading.waitForExistence(timeout: 10))
        reading.tap()                                   // enter edit mode

        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 3))
        // The running run is short, so its start handle covers the block; tapping
        // the handle (a tap, not a drag) opens the details popup.
        app.descendants(matching: .any)["edit-handle-start"].tap()  // -> details popup

        let deleteButton = app.descendants(matching: .any)["delete-entry"]
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 3),
                      "the running run's popup should offer a delete-and-stop action")
        add(screenshot(app, name: "running-delete-popup"))
        deleteButton.tap()

        // The running block is gone from the timeline…
        XCTAssertFalse(runningBlock(app).waitForExistence(timeout: 3),
                       "deleting the running run should remove it from the timeline")

        // …and the timer really stopped: Home shows the idle placeholder.
        app.swipeRight()
        XCTAssertTrue(app.staticTexts["No timer running"].waitForExistence(timeout: 3),
                      "deleting the running run should also stop the timer")
    }

    func testCanScrollWhileEditing() throws {
        let app = launchedApp()

        // Enter edit mode on the running run (near the bottom), so the whole
        // upper screen is a handle-free area we can safely swipe on.
        let reading = runningBlock(app)
        XCTAssertTrue(reading.waitForExistence(timeout: 10))
        reading.tap()
        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].waitForExistence(timeout: 3))

        // A run higher up the timeline is our scroll reference.
        let focus = app.descendants(matching: .any)["event-Focus"]
        XCTAssertTrue(focus.waitForExistence(timeout: 3), "an earlier run should be visible to reference")
        let before = focus.frame.minY

        // Swipe down in the upper (handle-free) region to scroll toward earlier
        // times — this should move the timeline even though we're editing.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            .press(forDuration: 0.05,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))

        XCTAssertTrue(app.descendants(matching: .any)["editing-block"].exists,
                      "scrolling should not drop us out of edit mode")
        XCTAssertGreaterThan(focus.frame.minY, before + 40,
                             "the timeline should scroll while in edit mode")
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
