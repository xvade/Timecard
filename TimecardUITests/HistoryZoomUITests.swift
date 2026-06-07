import XCTest

/// Drives the history screen's pinch-to-zoom with a real two-finger gesture
/// (which `simctl` can't synthesize). At this baseline we only assert that the
/// zoom changes the hour density (blocks grow/shrink) and that the timeline
/// stays populated — keeping the pinch centered on the fingers is being rebuilt
/// next, so there's no focal-centering assertion here yet.
final class HistoryZoomUITests: XCTestCase {
    private func launchedApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"   // seed deterministic data, start on History
        app.launch()
        return app
    }

    /// The seeded two-hour "Focus" run — tall and uniquely identified.
    private func focusBlock(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["event-Focus"]
    }

    // NOTE: A "pinch-in stays centered on the fingers" test is intentionally
    // absent at this baseline — the current zoom grows from the top, so a
    // zoomed-in block scrolls away. That test returns once focal centering is
    // rebuilt.

    func testPinchOutShrinksBlock() throws {
        let app = launchedApp()
        let focus = focusBlock(app)
        XCTAssertTrue(focus.waitForExistence(timeout: 10))
        let before = focus.frame.height

        focus.pinch(withScale: 0.5, velocity: -1.0)   // zoom out
        add(screenshot(app, name: "after-zoom-out"))

        XCTAssertTrue(focus.waitForExistence(timeout: 3), "Focus should still be on screen after zoom out")
        XCTAssertLessThan(focus.frame.height, before, "zoom out should make the block shorter")
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
