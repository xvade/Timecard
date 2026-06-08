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

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
