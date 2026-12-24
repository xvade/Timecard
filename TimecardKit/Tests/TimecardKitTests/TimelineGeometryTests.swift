import XCTest
@testable import TimecardKit

/// The timeline's vertical axis across DST changes (US Pacific, 2026: spring
/// forward Mar 8, fall back Nov 1).
final class TimelineGeometryTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private func midnight(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func time(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func days(from start: Date, count: Int) -> [Date] {
        (0..<count).map { calendar.date(byAdding: .day, value: $0, to: start)! }
    }

    func testOrdinaryDaysAreTwentyFourHours() {
        let geometry = TimelineGeometry(days: days(from: midnight(2026, 6, 1), count: 3), calendar: calendar)
        XCTAssertEqual(geometry.lengthInHours(ofDay: 0), 24)
        XCTAssertEqual(geometry.startHours(ofDay: 2), 48)
        XCTAssertEqual(geometry.totalHours, 72)
    }

    func testFallBackDayIsTwentyFiveHoursAndShiftsLaterDays() {
        // Oct 31, Nov 1 (fall back), Nov 2.
        let geometry = TimelineGeometry(days: days(from: midnight(2026, 10, 31), count: 3), calendar: calendar)
        XCTAssertEqual(geometry.lengthInHours(ofDay: 1), 25)
        XCTAssertEqual(geometry.startHours(ofDay: 2), 49, "Nov 2 starts 24 + 25 hours down")
        XCTAssertEqual(geometry.totalHours, 73)
    }

    func testSpringForwardDayIsTwentyThreeHours() {
        let geometry = TimelineGeometry(days: days(from: midnight(2026, 3, 7), count: 3), calendar: calendar)
        XCTAssertEqual(geometry.lengthInHours(ofDay: 1), 23)
        XCTAssertEqual(geometry.startHours(ofDay: 2), 47)
    }

    /// The reported bug: after fall back, "now" (and everything drawn relative to
    /// a day's grid) must sit exactly where elapsed time puts it.
    func testNowAfterFallBackLinesUpWithItsDayGrid() {
        let geometry = TimelineGeometry(days: days(from: midnight(2026, 10, 31), count: 3), calendar: calendar)
        let now = time(11, 2, 13, 7)
        let today = geometry.dayIndex(atHours: geometry.hours(at: now))
        XCTAssertEqual(today, 2)
        // 13:07 on Nov 2 is 13h07m into that day's grid.
        XCTAssertEqual(geometry.hours(at: now) - geometry.startHours(ofDay: today), 13 + 7.0 / 60, accuracy: 1e-9)
    }

    func testDayIndexAtBoundariesAndClamping() {
        let geometry = TimelineGeometry(days: days(from: midnight(2026, 10, 31), count: 3), calendar: calendar)
        XCTAssertEqual(geometry.dayIndex(atHours: -5), 0)
        XCTAssertEqual(geometry.dayIndex(atHours: 23.99), 0)
        XCTAssertEqual(geometry.dayIndex(atHours: 24), 1)
        XCTAssertEqual(geometry.dayIndex(atHours: 48.5), 1, "the 25th hour of Nov 1 is still Nov 1")
        XCTAssertEqual(geometry.dayIndex(atHours: 49), 2)
        XCTAssertEqual(geometry.dayIndex(atHours: 1_000), 2)
    }

    func testDateAtHoursInvertsHoursAt() {
        let geometry = TimelineGeometry(days: days(from: midnight(2026, 10, 31), count: 3), calendar: calendar)
        let instant = time(11, 2, 9, 30)
        XCTAssertEqual(geometry.date(atHours: geometry.hours(at: instant)), instant)
    }

    func testHourMarksFollowTheLocalClock() {
        let formatter = DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "H"
        func labels(_ day: Date) -> [String] {
            TimelineGeometry.hourMarks(forDayStarting: day, calendar: calendar).map(formatter.string)
        }

        XCTAssertEqual(labels(midnight(2026, 6, 1)).count, 24)
        XCTAssertEqual(Array(labels(midnight(2026, 11, 1)).prefix(4)), ["0", "1", "1", "2"],
                       "fall back repeats 1 AM")
        XCTAssertEqual(labels(midnight(2026, 11, 1)).count, 25)
        XCTAssertEqual(Array(labels(midnight(2026, 3, 8)).prefix(3)), ["0", "1", "3"],
                       "spring forward skips 2 AM")
        XCTAssertEqual(labels(midnight(2026, 3, 8)).count, 23)
    }

    func testEmptyGeometry() {
        let geometry = TimelineGeometry(days: [], calendar: calendar)
        XCTAssertEqual(geometry.totalHours, 0)
        XCTAssertEqual(geometry.dayIndex(atHours: 5), 0)
        XCTAssertNil(geometry.date(atHours: 1))
    }

    func testOnlyDaysAddedAtTheTopMoveTheView() {
        let start = midnight(2026, 6, 10)
        let before = TimelineGeometry(days: days(from: start, count: 5), calendar: calendar)

        // Midnight passes: a day is added at the bottom. Nothing above moved.
        let nextDay = TimelineGeometry(days: days(from: start, count: 6), calendar: calendar)
        XCTAssertEqual(nextDay.hoursAddedAbove(before.origin), 0)

        // Older days are loaded: the old top is now three days down.
        let older = TimelineGeometry(days: days(from: midnight(2026, 6, 7), count: 8), calendar: calendar)
        XCTAssertEqual(older.hoursAddedAbove(before.origin), 72)

        // Both at once (older days loaded just as the day changed).
        let both = TimelineGeometry(days: days(from: midnight(2026, 6, 7), count: 9), calendar: calendar)
        XCTAssertEqual(both.hoursAddedAbove(before.origin), 72)

        XCTAssertEqual(before.hoursAddedAbove(nil), 0, "the first layout has nothing to compare with")
        XCTAssertEqual(before.hoursAddedAbove(older.origin), 0, "days taken away at the top are not days added")
    }

    func testDaysAddedAtTheTopAcrossFallBackCountTheExtraHour() {
        let before = TimelineGeometry(days: days(from: midnight(2026, 11, 2), count: 2), calendar: calendar)
        let older = TimelineGeometry(days: days(from: midnight(2026, 11, 1), count: 3), calendar: calendar)
        XCTAssertEqual(older.hoursAddedAbove(before.origin), 25)
    }
}
