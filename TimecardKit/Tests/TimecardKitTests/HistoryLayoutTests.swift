import XCTest
@testable import TimecardKit

final class HistoryLayoutTests: XCTestCase {
    // A fixed calendar/timezone so day boundaries are deterministic.
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }()

    /// Local midnight for a given Y/M/D in the test calendar.
    private func day(_ year: Int, _ month: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: d))!
    }

    private func at(_ year: Int, _ month: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: d, hour: h, minute: min))!
    }

    private func entry(_ name: String, from: Date, to: Date, id: UUID = UUID(), timerID: UUID = UUID()) -> TimeEntry {
        TimeEntry(id: id, timerID: timerID, timerName: name, startedAt: from, stoppedAt: to)
    }

    func testSingleEventWithinDay() {
        let e = entry("Work", from: at(2026, 6, 6, 9), to: at(2026, 6, 6, 10, 30))
        let events = HistoryLayout.events(from: [e], onDayStarting: day(2026, 6, 6), calendar: calendar)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].duration, 90 * 60)
        XCTAssertFalse(events[0].continuesFromPreviousDay)
        XCTAssertFalse(events[0].continuesIntoNextDay)
    }

    func testEventOnOtherDayExcluded() {
        let e = entry("Work", from: at(2026, 6, 5, 9), to: at(2026, 6, 5, 10))
        let events = HistoryLayout.events(from: [e], onDayStarting: day(2026, 6, 6), calendar: calendar)
        XCTAssertTrue(events.isEmpty)
    }

    func testMidnightSpanningRunSplitsAcrossTwoDays() {
        // 23:30 on the 6th to 00:30 on the 7th.
        let e = entry("Night", from: at(2026, 6, 6, 23, 30), to: at(2026, 6, 7, 0, 30))

        let day6 = HistoryLayout.events(from: [e], onDayStarting: day(2026, 6, 6), calendar: calendar)
        XCTAssertEqual(day6.count, 1)
        XCTAssertEqual(day6[0].start, at(2026, 6, 6, 23, 30))
        XCTAssertEqual(day6[0].end, day(2026, 6, 7))            // clipped at midnight
        XCTAssertFalse(day6[0].continuesFromPreviousDay)
        XCTAssertTrue(day6[0].continuesIntoNextDay)

        let day7 = HistoryLayout.events(from: [e], onDayStarting: day(2026, 6, 7), calendar: calendar)
        XCTAssertEqual(day7.count, 1)
        XCTAssertEqual(day7[0].start, day(2026, 6, 7))          // clipped at midnight
        XCTAssertEqual(day7[0].end, at(2026, 6, 7, 0, 30))
        XCTAssertTrue(day7[0].continuesFromPreviousDay)
        XCTAssertFalse(day7[0].continuesIntoNextDay)

        // The two halves carry distinct ids (so SwiftUI can render both).
        XCTAssertNotEqual(day6[0].id, day7[0].id)
    }

    func testEventsAreSortedByStart() {
        let later = entry("B", from: at(2026, 6, 6, 14), to: at(2026, 6, 6, 15))
        let earlier = entry("A", from: at(2026, 6, 6, 8), to: at(2026, 6, 6, 9))
        let events = HistoryLayout.events(from: [later, earlier], onDayStarting: day(2026, 6, 6), calendar: calendar)
        XCTAssertEqual(events.map(\.timerName), ["A", "B"])
    }

    func testActiveRunIncludedAsInProgressEndingNow() {
        let run = ActiveRun(timerID: UUID(), timerName: "Work/Focus", startedAt: at(2026, 6, 6, 16))
        let now = at(2026, 6, 6, 16, 45)
        let events = HistoryLayout.events(from: [], activeRun: run, now: now,
                                          onDayStarting: day(2026, 6, 6), calendar: calendar)
        XCTAssertEqual(events.count, 1)
        XCTAssertTrue(events[0].isInProgress)
        XCTAssertEqual(events[0].end, now)
        XCTAssertEqual(events[0].duration, 45 * 60)
    }

    func testActiveRunSpanningMidnightShowsOnToday() {
        // Started 23:00 yesterday, still running at 01:00 today.
        let run = ActiveRun(timerID: UUID(), timerName: "Overnight", startedAt: at(2026, 6, 6, 23))
        let now = at(2026, 6, 7, 1)
        let today = HistoryLayout.events(from: [], activeRun: run, now: now,
                                         onDayStarting: day(2026, 6, 7), calendar: calendar)
        XCTAssertEqual(today.count, 1)
        XCTAssertTrue(today[0].isInProgress)
        XCTAssertTrue(today[0].continuesFromPreviousDay)
        XCTAssertEqual(today[0].start, day(2026, 6, 7))
        XCTAssertEqual(today[0].end, now)
    }

    func testZeroLengthSliverAtBoundaryDropped() {
        // A run ending exactly at midnight contributes nothing to the next day.
        let e = entry("Edge", from: at(2026, 6, 6, 23), to: day(2026, 6, 7))
        let nextDay = HistoryLayout.events(from: [e], onDayStarting: day(2026, 6, 7), calendar: calendar)
        XCTAssertTrue(nextDay.isEmpty)
    }
}
