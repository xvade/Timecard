import XCTest
@testable import TimecardKit

/// Covers the color and search additions to ``TimecardStore``.
final class TimerColorStoreTests: XCTestCase {
    private var store: TimecardStore!

    override func setUp() {
        super.setUp()
        store = TimecardStore(storage: InMemoryTimecardStorage())
    }

    // MARK: Color

    func testNewTimersGetDistinctAutoColors() {
        let a = store.addTimer(name: "A")
        let b = store.addTimer(name: "B")
        XCTAssertEqual(a.color, TimerColor.preset(forIndex: 0))
        XCTAssertEqual(b.color, TimerColor.preset(forIndex: 1))
        XCTAssertNotEqual(a.color, b.color)
    }

    func testAddTimerRespectsExplicitColor() {
        let green = TimerColor(red: 0, green: 1, blue: 0)
        let timer = store.addTimer(name: "Work", color: green)
        XCTAssertEqual(timer.color, green)
    }

    func testSetColorUpdatesTimerAndPersists() {
        let timer = store.addTimer(name: "Work")
        let purple = TimerColor(red: 0.5, green: 0, blue: 0.5)
        store.setColor(timer.id, to: purple)
        XCTAssertEqual(store.timers.first?.color, purple)

        // A reloaded store sees the persisted color.
        let reloaded = TimecardStore(storage: InMemoryTimecardStorage(initial: store.data))
        XCTAssertEqual(reloaded.timers.first?.color, purple)
    }

    func testSetColorIgnoresUnknownID() {
        store.addTimer(name: "Work")
        store.setColor(UUID(), to: TimerColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(store.timers.first?.color, TimerColor.preset(forIndex: 0))
    }

    // MARK: Search

    func testSearchEmptyReturnsAll() {
        store.addTimer(name: "Work")
        store.addTimer(name: "Email")
        XCTAssertEqual(store.timers(matching: "").count, 2)
        XCTAssertEqual(store.timers(matching: "   ").count, 2)
    }

    func testSearchIsCaseInsensitiveSubstring() {
        store.addTimer(name: "Deep Work")
        store.addTimer(name: "Email")
        store.addTimer(name: "Workout")
        let results = store.timers(matching: "work")
        XCTAssertEqual(Set(results.map(\.name)), ["Deep Work", "Workout"])
    }

    func testSearchTrimsQueryAndPreservesOrder() {
        let a = store.addTimer(name: "Alpha")
        store.addTimer(name: "Beta")
        let a2 = store.addTimer(name: "Alpine")
        let results = store.timers(matching: "  al ")
        XCTAssertEqual(results.map(\.id), [a.id, a2.id])
    }

    func testSearchNoMatchReturnsEmpty() {
        store.addTimer(name: "Work")
        XCTAssertTrue(store.timers(matching: "zzz").isEmpty)
    }
}
