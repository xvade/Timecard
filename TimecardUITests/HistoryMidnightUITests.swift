import XCTest

/// A run that crosses midnight is rendered as a single block (with a boundary
/// line through it), not split into one block per day.
final class HistoryMidnightUITests: XCTestCase {
    func testMidnightSpanningRunIsOneBlock() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST"] = "1"
        app.launch()

        // UI tests open on History, scrolled to "now" (the bottom). The seed's
        // "Overnight" run straddles the most recent midnight that is at least
        // six and a half hours back, so it is above now — scroll up (swipe down)
        // until it's on screen.
        let overnight = app.descendants(matching: .any)["event-Overnight"]
        XCTAssertTrue(overnight.waitForExistence(timeout: 10), "the overnight run should be in the timeline")

        var tries = 0
        while !overnight.isHittable && tries < 10 {
            app.swipeDown()
            tries += 1
        }
        XCTAssertTrue(overnight.isHittable, "scrolling up should reveal the overnight run")
        add(screenshot(app, name: "midnight-single-block"))

        // The crux: it's ONE block, not two day-halves sharing the identifier.
        let matches = app.descendants(matching: .any).matching(identifier: "event-Overnight")
        XCTAssertEqual(matches.count, 1, "a midnight-spanning run should be a single block")

        // And it's the whole 1-hour run, not a clipped ~30-minute half.
        XCTAssertGreaterThan(overnight.frame.height, 40,
                             "the single block should cover the run's full duration")
    }

    private func screenshot(_ app: XCUIApplication, name: String) -> XCTAttachment {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        return shot
    }
}
