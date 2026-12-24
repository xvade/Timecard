import Combine
import XCTest
@testable import TimecardKit

/// Runs never overlap and stay in start order, whatever edit is made; and what
/// is loaded is put into that shape.
final class RunEditingTests: XCTestCase {
    private let epoch = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func t(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }

    private let work = TimerDefinition(name: "Work")
    private let lunch = TimerDefinition(name: "Lunch")

    private func entry(_ timer: TimerDefinition, _ start: Double, _ end: Double) -> TimeEntry {
        TimeEntry(timerID: timer.id, timerName: timer.name, startedAt: t(start), stoppedAt: t(end))
    }

    private func makeStore(
        entries: [TimeEntry],
        activeRun: ActiveRun? = nil,
        timers: [TimerDefinition]? = nil
    ) -> (TimecardStore, InMemoryTimecardStorage) {
        let data = TimecardData(
            timers: timers ?? [work, lunch], entries: entries, activeRun: activeRun,
            topLevelColors: ["Work": .presets[0], "Lunch": .presets[1]]
        )
        let storage = InMemoryTimecardStorage(initial: data)
        return (TimecardStore(storage: storage, now: { self.t(600) }), storage)
    }

    private func assertNoOverlapAndSorted(_ store: TimecardStore, file: StaticString = #filePath, line: UInt = #line) {
        let entries = store.entries
        for (a, b) in zip(entries, entries.dropFirst()) {
            XCTAssertLessThanOrEqual(a.startedAt, b.startedAt, "sorted by start", file: file, line: line)
            XCTAssertLessThanOrEqual(a.stoppedAt, b.startedAt, "no overlap", file: file, line: line)
        }
        if let run = store.activeRun, let last = entries.last {
            XCTAssertLessThanOrEqual(last.stoppedAt, run.startedAt, "no overlap with the running timer", file: file, line: line)
        }
    }

    // MARK: The limits by themselves

    func testStartStopsAtThePreviousRunAndAMinuteBeforeTheEnd() {
        XCTAssertEqual(RunEditing.start(proposed: t(0), end: t(30), lowerBound: t(10)), t(10))
        XCTAssertEqual(RunEditing.start(proposed: t(29.5), end: t(30), lowerBound: t(10)), t(29))
        XCTAssertEqual(RunEditing.start(proposed: t(15), end: t(30), lowerBound: nil), t(15))
    }

    func testEndStopsAtTheNextRunAndAMinuteAfterTheStart() {
        XCTAssertEqual(RunEditing.end(proposed: t(90), start: t(10), upperBound: t(40)), t(40))
        XCTAssertEqual(RunEditing.end(proposed: t(10.2), start: t(10), upperBound: t(40)), t(11))
        XCTAssertEqual(RunEditing.end(proposed: t(25), start: t(10), upperBound: nil), t(25))
    }

    func testANeighborWinsOverTheMinimumLength() {
        // Half a minute of room: the run stays short rather than overlapping.
        XCTAssertEqual(RunEditing.start(proposed: t(0), end: t(10.5), lowerBound: t(10)), t(10))
        XCTAssertEqual(RunEditing.end(proposed: t(99), start: t(10), upperBound: t(10.5)), t(10.5))
        let squeezed = RunEditing.interval(start: t(0), end: t(99), lowerBound: t(10), upperBound: t(10.5))
        XCTAssertEqual(squeezed?.start, t(10))
        XCTAssertEqual(squeezed?.end, t(10.5))
        XCTAssertNil(RunEditing.interval(start: t(0), end: t(99), lowerBound: t(10), upperBound: t(10)), "no room at all")
    }

    func testIntervalOrdersItsEndsAndMakesUpTheMinimumLength() {
        let flipped = RunEditing.interval(start: t(20), end: t(5), lowerBound: nil, upperBound: nil)
        XCTAssertEqual(flipped?.start, t(5))
        XCTAssertEqual(flipped?.end, t(20))
        // Too short, with the next run in the way: the start moves earlier instead.
        let pushed = RunEditing.interval(start: t(39.8), end: t(40), lowerBound: t(10), upperBound: t(40))
        XCTAssertEqual(pushed?.start, t(39))
        XCTAssertEqual(pushed?.end, t(40))
    }

    // MARK: The store

    func testUpdateEntryCannotOverlapTheRunsAroundIt() {
        let a = entry(work, 0, 10), b = entry(lunch, 20, 30), c = entry(work, 40, 50)
        let (store, _) = makeStore(entries: [a, b, c])
        store.updateEntry(b.id, startedAt: t(5), stoppedAt: t(45))
        XCTAssertEqual(store.entries[1].startedAt, t(10), "stops at the end of the run before")
        XCTAssertEqual(store.entries[1].stoppedAt, t(40), "stops at the start of the run after")
        assertNoOverlapAndSorted(store)
    }

    func testUpdateEntryCannotRunPastTheRunningTimer() {
        let a = entry(work, 0, 10)
        let run = ActiveRun(timerID: lunch.id, timerName: "Lunch", startedAt: t(20))
        let (store, _) = makeStore(entries: [a], activeRun: run)
        store.updateEntry(a.id, startedAt: t(0), stoppedAt: t(300))
        XCTAssertEqual(store.entries[0].stoppedAt, t(20))
        assertNoOverlapAndSorted(store)
    }

    func testARunningTimerCannotBePulledBackOverTheRunBeforeIt() {
        // Started 30 seconds after the previous run ended, and "now" is 40
        // seconds after that: there is no room for a full minute.
        let a = entry(work, 0, 10)
        let run = ActiveRun(timerID: lunch.id, timerName: "Lunch", startedAt: t(10.5))
        let (store, _) = makeStore(entries: [a], activeRun: run)
        store.updateActiveRunStart(t(5), now: t(10.5).addingTimeInterval(40))
        XCTAssertEqual(store.activeRun?.startedAt, t(10), "it stops at the end of the previous run")
        assertNoOverlapAndSorted(store)
    }

    func testAGapFillIsFiledInStartOrder() throws {
        let a = entry(work, 0, 10), c = entry(work, 40, 50)
        let (store, storage) = makeStore(entries: [a, c])
        let id = try XCTUnwrap(store.createGapFillEntry(at: t(20), now: t(600)))
        XCTAssertEqual(store.entries.map(\.id), [a.id, id, c.id])
        XCTAssertEqual(storage.stored.entries.map(\.id), [a.id, id, c.id], "and saved that way")
        assertNoOverlapAndSorted(store)
    }

    func testStoppingATimerFilesItsRunInStartOrder() {
        let (store, _) = makeStore(entries: [entry(work, 0, 10), entry(lunch, 700, 710)])   // one run "in the future"
        store.startTimer(work.id, at: t(100))
        store.stopTimer(at: t(130))
        XCTAssertEqual(store.entries.map(\.startedAt), [t(0), t(100), t(700)])
    }

    func testAGapFillPassesOverADeletedTimer() throws {
        let gone = TimerDefinition(name: "Gone")
        let a = entry(work, 0, 10), c = entry(gone, 40, 50)
        let (store, _) = makeStore(entries: [a, c])       // "Gone" is not among the timers
        XCTAssertEqual(store.gapFill(at: t(20), now: t(600))?.timerID, work.id,
                       "the run after the gap belongs to a deleted timer, so the one before it is used")

        let (onlyGone, _) = makeStore(entries: [entry(gone, 0, 10), entry(gone, 40, 50)])
        XCTAssertEqual(onlyGone.gapFill(at: t(20), now: t(600))?.timerName, "Gone",
                       "with no existing timer on either side the gap can still be filled")

        let (normal, _) = makeStore(entries: [entry(work, 0, 10), entry(lunch, 40, 50)])
        XCTAssertEqual(normal.gapFill(at: t(20), now: t(600))?.timerID, lunch.id, "unchanged: the run after the gap")
    }

    // MARK: What is loaded

    func testRunsLoadedOutOfOrderAreSorted() {
        let a = entry(work, 0, 10), b = entry(lunch, 20, 30), c = entry(work, 40, 50)
        let (store, storage) = makeStore(entries: [a, c, b])
        XCTAssertEqual(store.entries.map(\.id), [a.id, b.id, c.id])
        XCTAssertEqual(storage.saveCount, 0, "sorting what was read is not a change to save")

        var publishes = 0
        let watching = store.objectWillChange.sink { publishes += 1 }
        XCTAssertTrue(store.reload())
        XCTAssertEqual(publishes, 0, "the same file read again is the same document")
        watching.cancel()
    }

    func testTwoTimersOnOnePathAreToldApartOnLoad() {
        let first = TimerDefinition(name: "Work/Email"), second = TimerDefinition(name: "Work/Email")
        let run = ActiveRun(timerID: second.id, timerName: "Work/Email", startedAt: t(0))
        let (store, _) = makeStore(entries: [], activeRun: run, timers: [first, second, lunch])
        XCTAssertEqual(store.timers.map(\.name), ["Work/Email", "Work/Email (2)", "Lunch"])
        XCTAssertEqual(store.timers.map(\.id), [first.id, second.id, lunch.id], "both keep their ids")
        XCTAssertEqual(store.activeRun?.timerName, "Work/Email (2)")
    }

    func testARestoredBackupIsNormalizedToo() {
        let (store, storage) = makeStore(entries: [])
        let a = entry(work, 0, 10), b = entry(work, 20, 30)
        let twins = [TimerDefinition(name: "Work"), TimerDefinition(name: "Work"), TimerDefinition(name: "Work (2)")]
        store.restore(TimecardData(timers: twins, entries: [b, a]))
        XCTAssertEqual(store.timers.map(\.name), ["Work", "Work (3)", "Work (2)"])
        XCTAssertEqual(store.entries.map(\.id), [a.id, b.id])
        XCTAssertEqual(storage.stored.entries.map(\.id), [a.id, b.id])
    }

    func testATimerAndAFolderOfTheSameNameAreLeftAlone() {
        let (store, _) = makeStore(entries: [], timers: [TimerDefinition(name: "Work"), TimerDefinition(name: "Work/Email")])
        XCTAssertEqual(store.timers.map(\.name), ["Work", "Work/Email"])
    }
}
