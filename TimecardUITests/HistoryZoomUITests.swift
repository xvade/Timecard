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

    func testPinchInZoomsAndStaysCenteredOnFingers() throws {
        let app = launchedApp()
        let focus = focusBlock(app)
        XCTAssertTrue(focus.waitForExistence(timeout: 10), "Focus block should be visible on History")
        let before = focus.frame
        add(screenshot(app, name: "before"))

        focus.pinch(withScale: 1.8, velocity: 1.0)   // zoom in, centered on Focus
        add(screenshot(app, name: "after-zoom-in"))

        XCTAssertTrue(focus.waitForExistence(timeout: 3), "Focus should still be on screen after zoom in")
        let after = focus.frame
        XCTAssertGreaterThan(after.height, before.height * 1.2, "zoom in should make the block taller")
        let drift = abs(after.midY - before.midY)
        XCTAssertLessThan(drift, 120,
            "focal point drifted \(drift)pt (before midY \(before.midY) → after \(after.midY)) — zoom not centered on the pinch")
    }

    func testPinchOutShrinksBlock() throws {
        let app = launchedApp()
        let focus = focusBlock(app)
        XCTAssertTrue(focus.waitForExistence(timeout: 10))
        let before = focus.frame.height

        focus.pinch(withScale: 0.5, velocity: -1.0)   // zoom out
        add(screenshot(app, name: "after-zoom-out"))

        XCTAssertTrue(focus.waitForExistence(timeout: 3), "Focus should stay on screen (no blank) after zoom out")
        XCTAssertLessThan(focus.frame.height, before, "zoom out should make the block shorter")
    }

    /// Zooming all the way in must not crash (regression guard for the
    /// large-drawing-surface out-of-memory crash).
    func testAggressiveZoomInDoesNotCrash() throws {
        let app = launchedApp()
        let focus = focusBlock(app)
        XCTAssertTrue(focus.waitForExistence(timeout: 10))
        focus.pinch(withScale: 6.0, velocity: 3.0)   // zoom way in
        focus.pinch(withScale: 5.0, velocity: 2.0)   // and again, near max
        add(screenshot(app, name: "after-aggressive-zoom"))
        // If the app crashed, the element query below can't run.
        XCTAssertTrue(app.descendants(matching: .any)["event-Focus"].waitForExistence(timeout: 3)
                      || app.staticTexts["Today"].exists,
                      "app should still be alive and showing the timeline")
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
