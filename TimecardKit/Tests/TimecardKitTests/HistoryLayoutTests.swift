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

    func testSubMinuteActiveRunDrawnAtMinimumLength() {
        // Running only 20s: it should render as a full minute so it stays tappable.
        let run = ActiveRun(timerID: UUID(), timerName: "Work", startedAt: at(2026, 6, 6, 16))
        let now = at(2026, 6, 6, 16).addingTimeInterval(20)
        let events = HistoryLayout.events(from: [], activeRun: run, now: now,
                                          onDayStarting: day(2026, 6, 6), calendar: calendar)
        XCTAssertEqual(events.count, 1)
        XCTAssertTrue(events[0].isInProgress)
        XCTAssertEqual(events[0].start, run.startedAt)
        XCTAssertEqual(events[0].duration, 60, "a sub-minute run is padded up to one minute")

        let runs = HistoryLayout.timelineRuns(from: [], activeRun: run, now: now, calendar: calendar)
        XCTAssertEqual(runs.count, 1)
        XCTAssertEqual(runs[0].duration, 60)
    }

    func testMinimumDisplayDurationGrowsAsTheTimelineIsZoomedOut() {
        // 44 points at 16 points an hour is 2 h 45 min.
        XCTAssertEqual(HistoryLayout.minimumInProgressDisplayDuration(hourHeight: 16), 2.75 * 3600, accuracy: 0.001)
        // At 60 points an hour, 44 minutes.
        XCTAssertEqual(HistoryLayout.minimumInProgressDisplayDuration(hourHeight: 60), 44 * 60, accuracy: 0.001)
        // At the app's largest zoom (2400 points an hour) a minute is 40 points,
        // so the minimum is still a little over a minute.
        XCTAssertEqual(HistoryLayout.minimumInProgressDisplayDuration(hourHeight: 2400), 66, accuracy: 0.001)
        // Where 44 points would be less than a minute, the one-minute floor holds.
        XCTAssertEqual(HistoryLayout.minimumInProgressDisplayDuration(hourHeight: 3600), 60)
        // A zoom that hasn't been measured yet must not divide by zero.
        XCTAssertEqual(HistoryLayout.minimumInProgressDisplayDuration(hourHeight: 0), 60)
    }

    func testRunningBlockIsTappableHeightAtEveryZoom() {
        let run = ActiveRun(timerID: UUID(), timerName: "Work", startedAt: at(2026, 6, 6, 16))
        let now = at(2026, 6, 6, 16).addingTimeInterval(5 * 60)
        for hourHeight in [16.0, 40, 60, 240, 2400] {
            let runs = HistoryLayout.timelineRuns(
                from: [], activeRun: run, now: now,
                minimumInProgressDuration: HistoryLayout.minimumInProgressDisplayDuration(hourHeight: hourHeight),
                calendar: calendar
            )
            let points = runs[0].duration / 3600 * hourHeight
            XCTAssertGreaterThanOrEqual(points, 44 - 0.001, "at \(hourHeight) points an hour")
            XCTAssertEqual(runs[0].start, run.startedAt, "the block still starts where the run started")
        }
        // A run already taller than the minimum is drawn at its real length.
        let long = HistoryLayout.timelineRuns(
            from: [], activeRun: run, now: at(2026, 6, 6, 20),
            minimumInProgressDuration: HistoryLayout.minimumInProgressDisplayDuration(hourHeight: 60),
            calendar: calendar
        )
        XCTAssertEqual(long[0].duration, 4 * 3600)
    }

    func testActiveRunPastAMinuteIsNotPadded() {
        // Once past a minute the block simply ends at now (no padding).
        let run = ActiveRun(timerID: UUID(), timerName: "Work", startedAt: at(2026, 6, 6, 16))
        let now = at(2026, 6, 6, 16).addingTimeInterval(200)
        let runs = HistoryLayout.timelineRuns(from: [], activeRun: run, now: now, calendar: calendar)
        XCTAssertEqual(runs[0].end, now)
        XCTAssertEqual(runs[0].duration, 200)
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

/// The continuous (un-split) timeline layout used to render a midnight-spanning
/// run as a single block.
final class TimelineRunsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    private func entry(_ name: String, from: Date, to: Date) -> TimeEntry {
        TimeEntry(timerID: UUID(), timerName: name, startedAt: from, stoppedAt: to)
    }

    func testRunWithinDayHasNoBoundaries() {
        let e = entry("Work", from: at(2026, 6, 6, 9), to: at(2026, 6, 6, 10, 30))
        let runs = HistoryLayout.timelineRuns(from: [e], calendar: calendar)
        XCTAssertEqual(runs.count, 1)
        XCTAssertEqual(runs[0].duration, 90 * 60)
        XCTAssertTrue(runs[0].dayBoundaries.isEmpty)
    }

    func testMidnightSpanningRunIsOneRunWithOneBoundary() {
        // 23:30 on the 6th to 00:30 on the 7th — one block, total duration 1h.
        let e = entry("Night", from: at(2026, 6, 6, 23, 30), to: at(2026, 6, 7, 0, 30))
        let runs = HistoryLayout.timelineRuns(from: [e], calendar: calendar)
        XCTAssertEqual(runs.count, 1, "a midnight-spanning run stays a single block")
        XCTAssertEqual(runs[0].start, at(2026, 6, 6, 23, 30))
        XCTAssertEqual(runs[0].end, at(2026, 6, 7, 0, 30))
        XCTAssertEqual(runs[0].duration, 60 * 60)
        XCTAssertEqual(runs[0].dayBoundaries, [day(2026, 6, 7)])
    }

    func testMultiDayRunCrossesEveryMidnight() {
        // Spans three midnights (6th 12:00 → 9th 12:00).
        let e = entry("Marathon", from: at(2026, 6, 6, 12), to: at(2026, 6, 9, 12))
        let runs = HistoryLayout.timelineRuns(from: [e], calendar: calendar)
        XCTAssertEqual(runs[0].dayBoundaries, [day(2026, 6, 7), day(2026, 6, 8), day(2026, 6, 9)])
    }

    func testBoundaryAtExactEndIsExcluded() {
        // Ending exactly at midnight: that midnight is the edge, not a crossing.
        let e = entry("Edge", from: at(2026, 6, 6, 23), to: day(2026, 6, 7))
        let runs = HistoryLayout.timelineRuns(from: [e], calendar: calendar)
        XCTAssertTrue(runs[0].dayBoundaries.isEmpty)
    }

    func testActiveRunSpanningMidnightIsOneInProgressRun() {
        let run = ActiveRun(timerID: UUID(), timerName: "Overnight", startedAt: at(2026, 6, 6, 23))
        let now = at(2026, 6, 7, 1)
        let runs = HistoryLayout.timelineRuns(from: [], activeRun: run, now: now, calendar: calendar)
        XCTAssertEqual(runs.count, 1)
        XCTAssertTrue(runs[0].isInProgress)
        XCTAssertEqual(runs[0].end, now)
        XCTAssertEqual(runs[0].dayBoundaries, [day(2026, 6, 7)])
    }

    func testNotBeforeClampsStartAndDropsOlderRuns() {
        let spanning = entry("Spanning", from: at(2026, 6, 5, 22), to: at(2026, 6, 6, 2))
        let old = entry("Old", from: at(2026, 6, 4, 9), to: at(2026, 6, 4, 10))
        let runs = HistoryLayout.timelineRuns(from: [old, spanning], notBefore: day(2026, 6, 6), calendar: calendar)
        XCTAssertEqual(runs.count, 1, "a run entirely before the cutoff is dropped")
        XCTAssertEqual(runs[0].start, day(2026, 6, 6), "a run starting earlier is clamped to the cutoff")
        XCTAssertTrue(runs[0].dayBoundaries.isEmpty, "no boundary remains once clamped past midnight")
    }

    func testRunsSortedByStart() {
        let later = entry("B", from: at(2026, 6, 6, 14), to: at(2026, 6, 6, 15))
        let earlier = entry("A", from: at(2026, 6, 6, 8), to: at(2026, 6, 6, 9))
        let runs = HistoryLayout.timelineRuns(from: [later, earlier], calendar: calendar)
        XCTAssertEqual(runs.map(\.timerName), ["A", "B"])
    }

    // MARK: Looking up the runs in a window

    func testEntriesOverlappingAWindowMatchesLookingAtEveryRun() {
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func at(_ minutes: Int) -> Date { base.addingTimeInterval(Double(minutes) * 60) }
        // Runs of mixed lengths with gaps, some touching: 0-10, 10-25, 40-41, 41-200, 300-310 …
        var runs: [TimeEntry] = []
        var cursor = 0
        for index in 0..<200 {
            let gap = [0, 0, 15, 3, 90][index % 5]
            let length = [10, 15, 1, 159, 10, 700][index % 6]
            cursor += gap
            runs.append(TimeEntry(timerID: UUID(), timerName: "T", startedAt: at(cursor), stoppedAt: at(cursor + length)))
            cursor += length
        }
        let end = cursor
        for (from, to) in [(0, 1), (0, end), (-50, 0), (-50, 1), (9, 10), (10, 11), (25, 40), (26, 39),
                           (41, 41 + 159), (end - 1, end + 10), (end, end + 10), (1000, 5000), (4321, 4322)] {
            let window = at(from)..<at(to)
            let expected = runs.filter { $0.stoppedAt > window.lowerBound && $0.startedAt < window.upperBound }
            XCTAssertEqual(HistoryLayout.entries(runs, overlapping: window).map(\.id), expected.map(\.id),
                           "window \(from)..<\(to)")
        }
        XCTAssertTrue(HistoryLayout.entries([], overlapping: at(0)..<at(10)).isEmpty)
        // Runs that touch the window's edges are outside it.
        XCTAssertEqual(HistoryLayout.entries(runs, overlapping: at(10)..<at(25)).count, 1)
    }

    func testARunLyingAcrossOthersIsStillFound() {
        // Data that should not exist, but has: one run spanning months, with
        // ordinary runs inside it. It must not drop out of the window.
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func day(_ days: Double) -> Date { base.addingTimeInterval(days * 86_400) }
        let summer = TimeEntry(timerID: UUID(), timerName: "Admin", startedAt: day(0), stoppedAt: day(90))
        let inside = (1...80).map {
            TimeEntry(timerID: UUID(), timerName: "Work", startedAt: day(Double($0)), stoppedAt: day(Double($0) + 0.3))
        }
        let found = HistoryLayout.entries([summer] + inside, overlapping: day(60.5)..<day(61.5))
        XCTAssertEqual(found.map(\.id), [summer.id, inside[60].id])
    }

    func testARunAcrossTheWholeWindowIsFound() {
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let long = TimeEntry(timerID: UUID(), timerName: "Sleep",
                             startedAt: base, stoppedAt: base.addingTimeInterval(5 * 86_400))
        let window = base.addingTimeInterval(2 * 86_400)..<base.addingTimeInterval(3 * 86_400)
        XCTAssertEqual(HistoryLayout.entries([long], overlapping: window).map(\.id), [long.id])
    }
}
