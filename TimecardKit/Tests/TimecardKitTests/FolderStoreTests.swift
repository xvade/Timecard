import XCTest
@testable import TimecardKit

/// Path/folder behavior and id stability in ``TimecardStore``.
final class FolderStoreTests: XCTestCase {
    private var store: TimecardStore!

    override func setUp() {
        super.setUp()
        store = TimecardStore(storage: InMemoryTimecardStorage())
    }

    // MARK: Paths on add / rename

    func testAddTimerNormalizesPath() {
        let t = store.addTimer(name: "  Work / Meetings / Standup ")
        XCTAssertEqual(t.name, "Work/Meetings/Standup")
        XCTAssertEqual(t.displayName, "Standup")
        XCTAssertEqual(t.folderComponents, ["Work", "Meetings"])
    }

    func testRenameCanMoveBetweenFolders() {
        let t = store.addTimer(name: "Inbox/Email")
        store.renameTimer(t.id, to: "Work/Email")
        XCTAssertEqual(store.timers.first?.name, "Work/Email")
        XCTAssertEqual(store.timers.first?.id, t.id, "id is preserved across rename/move")
    }

    // MARK: Stable id

    func testIdPreservedAcrossRenameAndFolderMove() {
        let t = store.addTimer(name: "Standup")
        let originalID = t.id
        store.renameTimer(t.id, to: "Daily Standup")
        store.renameTimer(t.id, to: "Work/Meetings/Daily Standup")
        XCTAssertEqual(store.timers.first?.id, originalID)
    }

    func testRecreatedTimerGetsDifferentId() {
        let a = store.addTimer(name: "Work/Email")
        store.removeTimer(a.id)
        let b = store.addTimer(name: "Work/Email")
        XCTAssertNotEqual(a.id, b.id, "a new timer with the same path is a distinct timer")
    }

    func testRunsCarryTheStableTimerID() {
        let t = store.addTimer(name: "Work/Email")
        store.startTimer(t.id, at: Date(timeIntervalSince1970: 0))
        store.renameTimer(t.id, to: "Archive/Email")            // move while running
        store.stopTimer(at: Date(timeIntervalSince1970: 60))
        XCTAssertEqual(store.entries.first?.timerID, t.id)
        XCTAssertEqual(store.entries.first?.timerName, "Archive/Email", "snapshot reflects move")
    }

    // MARK: Folder rename

    func testRenameFolderRePathsDescendantsKeepingIds() {
        let standup = store.addTimer(name: "Work/Meetings/Standup")
        let oneOnone = store.addTimer(name: "Work/Meetings/1:1")
        let email = store.addTimer(name: "Work/Email")          // sibling, must be untouched

        store.renameFolder(["Work", "Meetings"], to: "Syncs")

        XCTAssertEqual(timer(standup.id)?.name, "Work/Syncs/Standup")
        XCTAssertEqual(timer(oneOnone.id)?.name, "Work/Syncs/1:1")
        XCTAssertEqual(timer(email.id)?.name, "Work/Email", "siblings outside the folder are untouched")
        // ids unchanged
        XCTAssertEqual(timer(standup.id)?.id, standup.id)
    }

    func testRenameRootFolder() {
        let a = store.addTimer(name: "Work/Email")
        let b = store.addTimer(name: "Work/Meetings/Standup")
        store.renameFolder(["Work"], to: "Job")
        XCTAssertEqual(timer(a.id)?.name, "Job/Email")
        XCTAssertEqual(timer(b.id)?.name, "Job/Meetings/Standup")
    }

    func testRenameFolderUpdatesRunningTimerName() {
        let t = store.addTimer(name: "Work/Meetings/Standup")
        store.startTimer(t.id)
        store.renameFolder(["Work", "Meetings"], to: "Syncs")
        XCTAssertEqual(store.activeRun?.timerName, "Work/Syncs/Standup")
    }

    func testRenameFolderIgnoresBlankAndUnknown() {
        let t = store.addTimer(name: "Work/Email")
        store.renameFolder(["Work"], to: "   ")     // blank -> ignored
        store.renameFolder(["Nope"], to: "X")       // no match -> ignored
        XCTAssertEqual(timer(t.id)?.name, "Work/Email")
    }

    // MARK: Unique paths

    func testAddingAnExistingPathReturnsTheExistingTimer() {
        let original = store.addTimer(name: "Work/Email")
        let again = store.addTimer(name: " Work / Email ", color: TimerColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(again.id, original.id)
        XCTAssertEqual(store.timers.count, 1)
        XCTAssertNotEqual(store.topLevelColor("Work"), TimerColor(red: 1, green: 0, blue: 0),
                          "a rejected add doesn't recolor the group")
    }

    func testSameLeafInDifferentFoldersIsAllowed() {
        store.addTimer(name: "Work/Standup")
        store.addTimer(name: "Personal/Standup")
        XCTAssertEqual(store.timers.count, 2)
    }

    func testPathsAreCaseSensitive() {
        store.addTimer(name: "Work/Email")
        store.addTimer(name: "work/email")
        XCTAssertEqual(store.timers.count, 2)
    }

    func testRenameOntoAnotherTimersPathIsIgnored() {
        store.addTimer(name: "Work/Email")
        let other = store.addTimer(name: "Work/Inbox")
        XCTAssertFalse(store.renameTimer(other.id, to: "Work / Email"))
        XCTAssertEqual(timer(other.id)?.name, "Work/Inbox")
    }

    func testRenameToItsOwnPathSucceeds() {
        let t = store.addTimer(name: "Work/Email")
        XCTAssertTrue(store.renameTimer(t.id, to: "Work/Email"))
    }

    func testTimerExistsAtPath() {
        let t = store.addTimer(name: "Work/Email")
        XCTAssertTrue(store.timerExists(atPath: "Work / Email"))
        XCTAssertFalse(store.timerExists(atPath: "Work/Email", excluding: t.id))
        XCTAssertFalse(store.timerExists(atPath: "Work/Inbox"))
        XCTAssertFalse(store.timerExists(atPath: "  "))
    }

    func testFolderExistsOnlyForStrictPrefixes() {
        store.addTimer(name: "Work/Meetings/Standup")
        XCTAssertTrue(store.folderExists(atPath: "Work"))
        XCTAssertTrue(store.folderExists(atPath: "Work/Meetings/"))
        XCTAssertFalse(store.folderExists(atPath: "Work/Meetings/Standup"), "a timer, not a folder")
        XCTAssertFalse(store.folderExists(atPath: "Wor"))
        XCTAssertFalse(store.folderExists(atPath: ""))
    }

    /// The reported bug: inside folder `Work`, the add field is pre-filled with
    /// "Work/", which normalizes to `Work` — that must not be addable.
    func testCannotAddATimerAtAFoldersPath() {
        store.addTimer(name: "Work/Email")
        XCTAssertFalse(store.canAddTimer(named: "Work/"))
        XCTAssertFalse(store.canAddTimer(named: "Work"))
        XCTAssertFalse(store.canAddTimer(named: "Work/Email"), "existing timer")
        XCTAssertFalse(store.canAddTimer(named: "   "))
        XCTAssertTrue(store.canAddTimer(named: "Work/Inbox"))
        XCTAssertTrue(store.canAddTimer(named: "Work/Email/Drafts"))
    }

    func testRenameFolderThatWouldCollideIsIgnoredEntirely() {
        let a = store.addTimer(name: "Inbox/Email")
        let b = store.addTimer(name: "Inbox/Calls")
        store.addTimer(name: "Work/Email")
        XCTAssertFalse(store.renameFolder(["Inbox"], to: "Work"))
        XCTAssertEqual(timer(a.id)?.name, "Inbox/Email")
        XCTAssertEqual(timer(b.id)?.name, "Inbox/Calls", "no partial rename")
    }

    func testRenameFolderMergingWithoutCollisionIsAllowed() {
        let a = store.addTimer(name: "Inbox/Calls")
        store.addTimer(name: "Work/Email")
        XCTAssertTrue(store.renameFolder(["Inbox"], to: "Work"))
        XCTAssertEqual(timer(a.id)?.name, "Work/Calls")
    }

    private func timer(_ id: UUID) -> TimerDefinition? {
        store.timers.first { $0.id == id }
    }

    // MARK: A timer can't be renamed onto a folder's path

    func testRenamingATimerOntoItsFoldersPathIsRefused() {
        let storage = InMemoryTimecardStorage()
        let store = TimecardStore(storage: storage)
        store.addTimer(name: "Work/Focus")
        let email = store.addTimer(name: "Work/Email")
        let saves = storage.saveCount

        // What backspacing `Work/Email` down to `Work/` and pressing Return asks for.
        XCTAssertFalse(store.canRenameTimer(email.id, to: "Work/"))
        XCTAssertFalse(store.renameTimer(email.id, to: "Work/"))
        XCTAssertEqual(store.timers.map(\.name), ["Work/Focus", "Work/Email"])
        XCTAssertEqual(storage.saveCount, saves, "a refused rename saves nothing")

        // Onto a sibling folder's path, too.
        store.addTimer(name: "Work/Meetings/Standup")
        XCTAssertFalse(store.renameTimer(email.id, to: "Work/Meetings"))
        XCTAssertTrue(store.canRenameTimer(email.id, to: "Work/Meetings/Email"))
        XCTAssertTrue(store.canRenameTimer(email.id, to: "Work/Email"), "the name it has")
    }

    func testAFoldersOnlyTimerCanTakeTheFoldersName() {
        let store = TimecardStore(storage: InMemoryTimecardStorage())
        let solo = store.addTimer(name: "Reading/Books")
        XCTAssertTrue(store.canRenameTimer(solo.id, to: "Reading"))
        XCTAssertTrue(store.renameTimer(solo.id, to: "Reading"), "the folder goes away with the move")
        XCTAssertEqual(store.timers.map(\.name), ["Reading"])
        XCTAssertFalse(store.folderExists(atPath: "Reading"))
    }
}
