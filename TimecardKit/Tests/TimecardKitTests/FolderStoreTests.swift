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

    private func timer(_ id: UUID) -> TimerDefinition? {
        store.timers.first { $0.id == id }
    }
}
