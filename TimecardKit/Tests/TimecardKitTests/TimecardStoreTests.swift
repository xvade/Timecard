import XCTest
@testable import TimecardKit

/// Exercises the core timer rules and persistence behavior of ``TimecardStore``.
/// A controllable clock makes every assertion about timing deterministic.
final class TimecardStoreTests: XCTestCase {
    /// Mutable clock the store reads `now` from.
    private var clock: Date!
    private var storage: InMemoryTimecardStorage!
    private var store: TimecardStore!

    private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() {
        super.setUp()
        clock = epoch
        storage = InMemoryTimecardStorage()
        store = TimecardStore(storage: storage, now: { self.clock })
    }

    /// Advances the injected clock and returns the new value.
    @discardableResult
    private func advance(by seconds: TimeInterval) -> Date {
        clock = clock.addingTimeInterval(seconds)
        return clock
    }

    // MARK: Adding / editing

    func testAddTimerAppendsAndPersists() {
        let before = storage.saveCount
        let timer = store.addTimer(name: "Work")
        XCTAssertEqual(store.timers.map(\.name), ["Work"])
        XCTAssertEqual(storage.stored.timers.first?.id, timer.id)
        XCTAssertEqual(storage.saveCount, before + 1, "adding a timer should persist")
    }

    func testAddTimerTrimsAndDefaultsBlankName() {
        let trimmed = store.addTimer(name: "  Email  ")
        XCTAssertEqual(trimmed.name, "Email")
        let blank = store.addTimer(name: "   ")
        XCTAssertEqual(blank.name, "Untitled")
    }

    func testRenameTimerUpdatesDefinitionAndIgnoresBlank() {
        let timer = store.addTimer(name: "Work")
        store.renameTimer(timer.id, to: "Deep Work")
        XCTAssertEqual(store.timers.first?.name, "Deep Work")

        store.renameTimer(timer.id, to: "   ")
        XCTAssertEqual(store.timers.first?.name, "Deep Work", "blank rename is ignored")
    }

    func testRenameRunningTimerUpdatesActiveRunButNotPastEntries() {
        let timer = store.addTimer(name: "Work")
        store.startTimer(timer.id)
        advance(by: 60)
        store.stopTimer()                      // one completed entry under "Work"
        store.startTimer(timer.id)             // now running again

        store.renameTimer(timer.id, to: "Focus")
        XCTAssertEqual(store.activeRun?.timerName, "Focus", "running header updates live")
        XCTAssertEqual(store.entries.first?.timerName, "Work", "history keeps original name")
    }

    // MARK: Starting / stopping

    func testStartTimerSetsActiveRun() {
        let timer = store.addTimer(name: "Work")
        store.startTimer(timer.id)
        XCTAssertEqual(store.activeRun?.timerID, timer.id)
        XCTAssertEqual(store.activeRun?.startedAt, epoch)
        XCTAssertTrue(store.entries.isEmpty)
    }

    func testStartingUnknownTimerDoesNothing() {
        store.startTimer(UUID())
        XCTAssertNil(store.activeRun)
        XCTAssertTrue(store.timers.isEmpty)
    }

    func testSwitchingTimersRecordsPreviousRun() {
        let work = store.addTimer(name: "Work")
        let email = store.addTimer(name: "Email")

        store.startTimer(work.id)
        advance(by: 90)
        store.startTimer(email.id)             // switch stops "Work"

        XCTAssertEqual(store.activeRun?.timerID, email.id)
        XCTAssertEqual(store.entries.count, 1)
        let recorded = store.entries[0]
        XCTAssertEqual(recorded.timerID, work.id)
        XCTAssertEqual(recorded.duration, 90)
        XCTAssertEqual(recorded.startedAt, epoch)
        XCTAssertEqual(recorded.stoppedAt, epoch.addingTimeInterval(90))
    }

    func testRestartingActiveTimerRecordsRunAndStartsFresh() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 120)
        store.startTimer(work.id)              // tap the running timer -> restart

        XCTAssertEqual(store.entries.count, 1, "previous run recorded")
        XCTAssertEqual(store.entries[0].duration, 120)
        XCTAssertEqual(store.activeRun?.timerID, work.id, "a new run is in progress")
        XCTAssertEqual(store.activeRun?.startedAt, epoch.addingTimeInterval(120))
    }

    func testStopTimerRecordsRunAndGoesIdle() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 90)
        store.stopTimer()

        XCTAssertNil(store.activeRun)
        XCTAssertFalse(store.isRunning)
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(store.entries[0].duration, 90)
    }

    func testStoppingSubMinuteRunDiscardsIt() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 59)              // accidental tap, under a minute
        store.stopTimer()
        XCTAssertNil(store.activeRun)
        XCTAssertTrue(store.entries.isEmpty, "runs under a minute are dropped as mistakes")
    }

    func testExactlyOneMinuteRunIsKept() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 60)
        store.stopTimer()
        XCTAssertEqual(store.entries.count, 1, "a full minute is kept (only shorter is dropped)")
    }

    func testSwitchingAwayFromSubMinuteRunCarriesTimeToNewTimer() {
        let work = store.addTimer(name: "Work")
        let email = store.addTimer(name: "Email")
        store.startTimer(work.id)
        advance(by: 20)              // quickly tapped the wrong timer
        store.startTimer(email.id)
        XCTAssertTrue(store.entries.isEmpty, "the short run isn't recorded on its own")
        XCTAssertEqual(store.activeRun?.timerID, email.id)
        XCTAssertEqual(store.activeRun?.startedAt, epoch,
                       "the new run inherits the short run's start (its 20s carry over)")
    }

    func testCarriedTimeIsIncludedWhenTheNewRunIsRecorded() {
        let work = store.addTimer(name: "Work")
        let email = store.addTimer(name: "Email")
        store.startTimer(work.id)
        advance(by: 20)              // 20s on Work, under a minute
        store.startTimer(email.id)   // Email inherits Work's start
        advance(by: 50)              // Email runs another 50s
        store.stopTimer()
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(store.entries[0].timerID, email.id)
        XCTAssertEqual(store.entries[0].duration, 70, "Work's 20s carried onto Email's 50s")
    }

    func testSwitchingAwayFromSubMinuteRunWithNoNewTimerStillDiscards() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 20)
        store.stopTimer()            // plain stop, nothing to carry into
        XCTAssertNil(store.activeRun)
        XCTAssertTrue(store.entries.isEmpty, "a short run with no successor is still dropped")
    }

    func testStopWhenIdleIsNoOp() {
        let before = storage.saveCount
        store.stopTimer()
        XCTAssertNil(store.activeRun)
        XCTAssertEqual(storage.saveCount, before, "no state change, no save")
    }

    func testStopBeforeStartProducesNoEntry() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        // Simulate a backwards clock change: stop "earlier" than start. The run
        // clamps to zero length and so is dropped (never a negative entry).
        store.stopTimer(at: epoch.addingTimeInterval(-30))
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertNil(store.activeRun)
    }

    // MARK: Removing

    func testRemoveRunningTimerRecordsItsRunThenRemoves() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 120)
        store.removeTimer(work.id)

        XCTAssertTrue(store.timers.isEmpty)
        XCTAssertNil(store.activeRun, "removed running timer is stopped")
        XCTAssertEqual(store.entries.count, 1, "its run is preserved in history")
        XCTAssertEqual(store.entries[0].duration, 120)
    }

    func testRemoveIdleTimerKeepsHistory() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 90)
        store.stopTimer()
        store.removeTimer(work.id)

        XCTAssertTrue(store.timers.isEmpty)
        XCTAssertEqual(store.entries.count, 1, "history survives deleting the timer")
    }

    // MARK: Reordering

    func testMoveTimersReorders() {
        let a = store.addTimer(name: "A")
        let b = store.addTimer(name: "B")
        let c = store.addTimer(name: "C")
        store.moveTimers(fromOffsets: IndexSet(integer: 0), toOffset: 3) // A to end
        XCTAssertEqual(store.timers.map(\.id), [b.id, c.id, a.id])
    }

    // MARK: Persistence / loading

    func testStateReloadsFromStorage() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)

        // A fresh store reading the same storage should see the running timer,
        // proving an in-progress run survives an app restart.
        let reloaded = TimecardStore(storage: storage, now: { self.clock })
        XCTAssertEqual(reloaded.timers.map(\.id), [work.id])
        XCTAssertEqual(reloaded.activeRun?.timerID, work.id)
    }

    func testReloadPicksUpChangesWrittenByAnotherStore() {
        // Two stores over the same storage stand in for the app and an App
        // Intent running in a separate process against the same file.
        let work = store.addTimer(name: "Work")
        let intentSideStore = TimecardStore(storage: storage, now: { self.clock })

        // The "intent" starts a timer; the app's in-memory copy is now stale.
        intentSideStore.startTimer(work.id)
        XCTAssertNil(store.activeRun)

        // Reloading on foreground reconciles it from disk.
        store.reload()
        XCTAssertEqual(store.activeRun?.timerID, work.id)

        // And a stop written elsewhere is likewise picked up.
        intentSideStore.stopTimer(at: clock.addingTimeInterval(120))
        store.reload()
        XCTAssertNil(store.activeRun)
    }

    func testReloadLeavesStateIntactWhenStorageFails() {
        let work = TimerDefinition(name: "Work")
        let flaky = FlakyTimecardStorage(TimecardData(timers: [work]))
        let s = TimecardStore(storage: flaky, now: { self.clock })
        s.startTimer(work.id)
        XCTAssertEqual(s.activeRun?.timerID, work.id)

        // A failed load must not wipe the live in-memory state.
        flaky.failLoads = true
        s.reload()
        XCTAssertEqual(s.activeRun?.timerID, work.id, "state is preserved when load throws")
        XCTAssertNotNil(s.lastSaveError, "the failure is surfaced")
    }

    func testAutosaveWritesCurrentState() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        let before = storage.saveCount
        store.autosave()
        XCTAssertEqual(storage.saveCount, before + 1)
    }

    func testUpdateEntryAdjustsTimesAndPersists() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 600)
        store.stopTimer()
        let entry = store.entries[0]
        let before = storage.saveCount

        let newStart = entry.startedAt.addingTimeInterval(-300)
        let newStop = entry.stoppedAt.addingTimeInterval(120)
        store.updateEntry(entry.id, startedAt: newStart, stoppedAt: newStop)

        XCTAssertEqual(store.entries[0].startedAt, newStart)
        XCTAssertEqual(store.entries[0].stoppedAt, newStop)
        XCTAssertGreaterThan(storage.saveCount, before, "editing an entry persists")
    }

    func testUpdateEntryOrdersTimesAndEnforcesMinimumDuration() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 600)
        store.stopTimer()
        let entry = store.entries[0]

        // Pass stop before start: it should be ordered, and held >= 60s apart.
        store.updateEntry(entry.id, startedAt: entry.startedAt, stoppedAt: entry.startedAt.addingTimeInterval(-100))
        let edited = store.entries[0]
        XCTAssertLessThanOrEqual(edited.startedAt, edited.stoppedAt)
        XCTAssertGreaterThanOrEqual(edited.duration, 60)
    }

    func testUpdateUnknownEntryIsIgnored() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 60)
        store.stopTimer()
        let before = storage.saveCount
        store.updateEntry(UUID(), startedAt: epoch, stoppedAt: epoch.addingTimeInterval(60))
        XCTAssertEqual(storage.saveCount, before, "no matching entry, no save")
    }

    func testDeleteEntryRemovesItAndPersists() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id); advance(by: 60); store.stopTimer()
        store.startTimer(work.id); advance(by: 60); store.stopTimer()
        XCTAssertEqual(store.entries.count, 2)
        let target = store.entries[0]
        let before = storage.saveCount

        store.deleteEntry(target.id)
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertFalse(store.entries.contains { $0.id == target.id })
        XCTAssertGreaterThan(storage.saveCount, before)

        store.deleteEntry(UUID())   // unknown -> no-op
        XCTAssertEqual(store.entries.count, 1)
    }

    func testReassignEntryUpdatesTimerAndName() {
        let work = store.addTimer(name: "Work")
        let errand = store.addTimer(name: "Personal/Errands")
        store.startTimer(work.id); advance(by: 60); store.stopTimer()
        let entry = store.entries[0]
        XCTAssertEqual(entry.timerID, work.id)

        store.reassignEntry(entry.id, toTimer: errand.id)
        XCTAssertEqual(store.entries[0].timerID, errand.id)
        XCTAssertEqual(store.entries[0].timerName, "Personal/Errands", "name snapshot follows the new timer")

        store.reassignEntry(entry.id, toTimer: UUID())   // unknown timer -> no-op
        XCTAssertEqual(store.entries[0].timerID, errand.id)
    }

    // MARK: Gap fill

    /// Two completed runs with a gap, plus a configurable now.
    private func makeGappyStore(now: TimeInterval = 3600) -> (work: UUID, email: UUID, now: Date) {
        let work = store.addTimer(name: "Work")
        let email = store.addTimer(name: "Email")
        store.startTimer(work.id, at: epoch); store.stopTimer(at: epoch.addingTimeInterval(600))
        store.startTimer(email.id, at: epoch.addingTimeInterval(1200)); store.stopTimer(at: epoch.addingTimeInterval(1800))
        return (work.id, email.id, epoch.addingTimeInterval(now))
    }

    func testGapFillBetweenRunsUsesNextTimer() {
        let s = makeGappyStore()
        let gap = store.gapFill(at: epoch.addingTimeInterval(900), now: s.now)
        XCTAssertEqual(gap?.start, epoch.addingTimeInterval(600), "gap starts at the previous run's end")
        XCTAssertEqual(gap?.end, epoch.addingTimeInterval(1200), "gap ends at the next run's start")
        XCTAssertEqual(gap?.timerID, s.email, "new run takes the next run's timer")
        XCTAssertEqual(gap?.timerName, "Email")
    }

    func testGapFillUpToNowFallsBackToPreviousTimer() {
        let s = makeGappyStore()   // last run ends at 1800, now is 3600, idle
        let gap = store.gapFill(at: epoch.addingTimeInterval(2400), now: s.now)
        XCTAssertEqual(gap?.start, epoch.addingTimeInterval(1800))
        XCTAssertEqual(gap?.end, s.now, "nothing after: the gap runs up to now")
        XCTAssertEqual(gap?.timerID, s.email, "with nothing after, the previous run's timer is used")
    }

    func testGapFillBeforeActiveRunUsesActiveRunsTimer() {
        let work = store.addTimer(name: "Work")
        let email = store.addTimer(name: "Email")
        store.startTimer(work.id, at: epoch); store.stopTimer(at: epoch.addingTimeInterval(600))
        store.startTimer(email.id, at: epoch.addingTimeInterval(1200))   // active, still running
        let gap = store.gapFill(at: epoch.addingTimeInterval(900), now: epoch.addingTimeInterval(1500))
        XCTAssertEqual(gap?.timerID, email.id, "the running timer counts as the entry after")
    }

    func testGapFillPicksTheNearestLaterRun() {
        let a = store.addTimer(name: "A"), b = store.addTimer(name: "B"), c = store.addTimer(name: "C")
        store.startTimer(a.id, at: epoch); store.stopTimer(at: epoch.addingTimeInterval(600))
        store.startTimer(b.id, at: epoch.addingTimeInterval(1200)); store.stopTimer(at: epoch.addingTimeInterval(1800))
        store.startTimer(c.id, at: epoch.addingTimeInterval(2400)); store.stopTimer(at: epoch.addingTimeInterval(3000))
        XCTAssertEqual(store.gapFill(at: epoch.addingTimeInterval(900), now: epoch.addingTimeInterval(4000))?.timerID, b.id)
        XCTAssertEqual(store.gapFill(at: epoch.addingTimeInterval(2000), now: epoch.addingTimeInterval(4000))?.timerID, c.id)
    }

    func testGapFillBeforeFirstRunIsNil() {  // open-ended past
        _ = makeGappyStore()
        XCTAssertNil(store.gapFill(at: epoch.addingTimeInterval(-100), now: epoch.addingTimeInterval(3600)))
    }

    func testGapFillInFutureIsNil() {
        let s = makeGappyStore(now: 1900)
        XCTAssertNil(store.gapFill(at: epoch.addingTimeInterval(2400), now: s.now))
    }

    // MARK: A tap below the "now" line

    func testATapBelowNowPicksTheRunningRun() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch)
        let now = epoch.addingTimeInterval(1200)
        let running = store.activeRun?.id
        XCTAssertNotNil(running)
        XCTAssertEqual(store.runningRunID(forTapAt: now.addingTimeInterval(1), now: now), running)
        XCTAssertEqual(store.runningRunID(forTapAt: now.addingTimeInterval(6 * 3600), now: now), running,
                       "however far below the line")
        XCTAssertEqual(store.runningRunID(forTapAt: now, now: now), running, "the line itself counts")
        XCTAssertNil(store.gapFill(at: now.addingTimeInterval(1), now: now), "and no run is made there")
    }

    func testATapAboveNowIsNotTheRunningRun() {
        let s = makeGappyStore(now: 3600)
        store.startTimer(s.work, at: epoch.addingTimeInterval(2400))
        XCTAssertNil(store.runningRunID(forTapAt: epoch.addingTimeInterval(2000), now: s.now),
                     "the gap before the running run is still a gap to fill")
        XCTAssertNotNil(store.gapFill(at: epoch.addingTimeInterval(2000), now: s.now))
        XCTAssertNil(store.runningRunID(forTapAt: epoch.addingTimeInterval(-100), now: s.now))
    }

    func testATapBelowNowWithNothingRunningDoesNothing() {
        let s = makeGappyStore(now: 3600)
        XCTAssertNil(store.runningRunID(forTapAt: s.now.addingTimeInterval(60), now: s.now))
        XCTAssertNil(store.gapFill(at: s.now.addingTimeInterval(60), now: s.now))
    }

    func testGapFillInsideRunIsNil() {
        let s = makeGappyStore()
        XCTAssertNil(store.gapFill(at: epoch.addingTimeInterval(300), now: s.now), "300s is inside the Work run")
    }

    func testGapFillBeforeActiveRunBoundedByItsStart() {
        let work = store.addTimer(name: "Work")
        let email = store.addTimer(name: "Email")
        store.startTimer(work.id, at: epoch); store.stopTimer(at: epoch.addingTimeInterval(600))
        store.startTimer(email.id, at: epoch.addingTimeInterval(1200))   // active, still running
        let gap = store.gapFill(at: epoch.addingTimeInterval(900), now: epoch.addingTimeInterval(1500))
        XCTAssertEqual(gap?.end, epoch.addingTimeInterval(1200), "gap is bounded by the active run's start")
    }

    func testCreateGapFillEntryAppendsAndReturnsID() {
        let s = makeGappyStore()
        let before = store.entries.count
        let id = store.createGapFillEntry(at: epoch.addingTimeInterval(900), now: s.now)
        XCTAssertNotNil(id)
        XCTAssertEqual(store.entries.count, before + 1)
        let created = store.entries.first { $0.id == id }
        XCTAssertEqual(created?.startedAt, epoch.addingTimeInterval(600))
        XCTAssertEqual(created?.stoppedAt, epoch.addingTimeInterval(1200))
        XCTAssertEqual(created?.timerID, s.email)
    }

    func testCreateGapFillEntryInFutureReturnsNilAndAddsNothing() {
        let s = makeGappyStore(now: 1900)
        let before = store.entries.count
        XCTAssertNil(store.createGapFillEntry(at: epoch.addingTimeInterval(2400), now: s.now))
        XCTAssertEqual(store.entries.count, before)
    }

    func testNeighborBoundsReturnsAdjacentEdges() {
        // Three sequential runs of one timer: A, B, C with gaps.
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch);                 store.stopTimer(at: epoch.addingTimeInterval(600))   // A 0–600
        store.startTimer(work.id, at: epoch.addingTimeInterval(1200)); store.stopTimer(at: epoch.addingTimeInterval(1800)) // B 1200–1800
        store.startTimer(work.id, at: epoch.addingTimeInterval(2400)); store.stopTimer(at: epoch.addingTimeInterval(3000)) // C 2400–3000

        let b = store.entries[1]
        let bounds = store.neighborBounds(forEntry: b.id)
        XCTAssertEqual(bounds.lower, epoch.addingTimeInterval(600), "B's lower = A's end")
        XCTAssertEqual(bounds.upper, epoch.addingTimeInterval(2400), "B's upper = C's start")
    }

    func testNeighborBoundsAtEnds() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch);                 store.stopTimer(at: epoch.addingTimeInterval(600))
        store.startTimer(work.id, at: epoch.addingTimeInterval(1200)); store.stopTimer(at: epoch.addingTimeInterval(1800))

        let first = store.entries[0]
        XCTAssertNil(store.neighborBounds(forEntry: first.id).lower, "first run has no previous")
        XCTAssertEqual(store.neighborBounds(forEntry: first.id).upper, epoch.addingTimeInterval(1200))

        let last = store.entries[1]
        XCTAssertEqual(store.neighborBounds(forEntry: last.id).lower, epoch.addingTimeInterval(600))
        XCTAssertNil(store.neighborBounds(forEntry: last.id).upper, "last run has no next (and nothing running)")
    }

    func testNeighborBoundsUsesActiveRunAsUpper() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch); store.stopTimer(at: epoch.addingTimeInterval(600))
        store.startTimer(work.id, at: epoch.addingTimeInterval(1200))   // active, started after the entry
        let entry = store.entries[0]
        XCTAssertEqual(store.neighborBounds(forEntry: entry.id).upper, epoch.addingTimeInterval(1200),
                       "the running timer bounds the previous entry's end")
    }

    // MARK: Editing the running run

    func testUpdateActiveRunStartMovesStartAndPersists() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch)
        let now = epoch.addingTimeInterval(3600)
        let before = storage.saveCount

        let newStart = epoch.addingTimeInterval(600)      // 10 min later
        store.updateActiveRunStart(newStart, now: now)

        XCTAssertEqual(store.activeRun?.startedAt, newStart)
        XCTAssertGreaterThan(storage.saveCount, before, "editing the running start persists")
    }

    func testUpdateActiveRunStartPreservesIdentity() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch)
        let id = store.activeRun?.id
        store.updateActiveRunStart(epoch.addingTimeInterval(60), now: epoch.addingTimeInterval(3600))
        XCTAssertEqual(store.activeRun?.id, id, "the run keeps its id across a start edit")
    }

    func testUpdateActiveRunStartClampsToPreviousRunEnd() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch)
        store.stopTimer(at: epoch.addingTimeInterval(600))            // entry ends at +600
        store.startTimer(work.id, at: epoch.addingTimeInterval(1200)) // running, starts at +1200

        // Try to drag the start back before the previous run's end.
        store.updateActiveRunStart(epoch.addingTimeInterval(120), now: epoch.addingTimeInterval(3600))
        XCTAssertEqual(store.activeRun?.startedAt, epoch.addingTimeInterval(600),
                       "start clamps to the previous run's end")
    }

    func testUpdateActiveRunStartClampsToNowMinusMinimum() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch)
        let now = epoch.addingTimeInterval(3600)

        // Try to drag the start past "now" — it must stay at least a minute back.
        store.updateActiveRunStart(now.addingTimeInterval(120), now: now)
        XCTAssertEqual(store.activeRun?.startedAt, now.addingTimeInterval(-60),
                       "start can't come within a minute of now")
    }

    func testDiscardActiveRunStopsWithoutRecording() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch)
        advance(by: 600)                                   // well over the minimum

        store.discardActiveRun()

        XCTAssertNil(store.activeRun, "the timer is stopped")
        XCTAssertTrue(store.entries.isEmpty, "the run is discarded, not recorded")
    }

    func testDiscardActiveRunWhenIdleIsNoOp() {
        let before = storage.saveCount
        store.discardActiveRun()
        XCTAssertEqual(storage.saveCount, before)
    }

    func testReassignActiveRunChangesTimerKeepingStart() {
        let work = store.addTimer(name: "Work")
        let email = store.addTimer(name: "Email")
        store.startTimer(work.id, at: epoch)
        let id = store.activeRun?.id

        store.reassignActiveRun(toTimer: email.id)

        XCTAssertEqual(store.activeRun?.timerID, email.id)
        XCTAssertEqual(store.activeRun?.timerName, "Email")
        XCTAssertEqual(store.activeRun?.startedAt, epoch, "reassign keeps the start time")
        XCTAssertEqual(store.activeRun?.id, id, "reassign keeps the run's id")
    }

    func testNeighborBoundsForActiveRunLowerIsPreviousEnd() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id, at: epoch); store.stopTimer(at: epoch.addingTimeInterval(600))
        store.startTimer(work.id, at: epoch.addingTimeInterval(1200))

        let bounds = store.neighborBoundsForActiveRun()
        XCTAssertEqual(bounds.lower, epoch.addingTimeInterval(600),
                       "lower bound is the previous run's end")
        XCTAssertNil(bounds.upper, "the running run has no upper neighbor — its end is now")
    }

    func testRestoreReplacesAllStateAndPersists() {
        // Start from some existing, running state.
        let old = store.addTimer(name: "Old Timer")
        store.startTimer(old.id)

        // Restore a different snapshot.
        let work = TimerDefinition(name: "Work", color: TimerColor(red: 1, green: 0, blue: 0))
        let entry = TimeEntry(
            timerID: work.id, timerName: "Work",
            startedAt: epoch, stoppedAt: epoch.addingTimeInterval(120)
        )
        store.restore(TimecardData(timers: [work], entries: [entry], activeRun: nil))

        XCTAssertEqual(store.timers.map(\.name), ["Work"])
        XCTAssertEqual(store.timers.first.map { store.color(for: $0) }, TimerColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertNil(store.activeRun, "restored snapshot had no running timer")
        XCTAssertEqual(storage.stored.timers.map(\.name), ["Work"], "restore is persisted")
    }
}

/// In-memory storage whose `load()` can be flipped to throw, so tests can drive
/// ``TimecardStore/reload()``'s failure path after a successful initial load.
private final class FlakyTimecardStorage: TimecardStorage {
    private(set) var stored: TimecardData
    var failLoads = false

    init(_ initial: TimecardData) { stored = initial }

    func load() throws -> TimecardData {
        if failLoads { throw CocoaError(.fileReadCorruptFile) }
        return stored
    }

    func save(_ data: TimecardData) throws { stored = data }

    func setAsideStoredData() throws {}
}
