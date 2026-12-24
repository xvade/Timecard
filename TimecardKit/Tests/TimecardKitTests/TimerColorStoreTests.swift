import XCTest
@testable import TimecardKit

/// Covers the color and search additions to ``TimecardStore``.
final class TimerColorStoreTests: XCTestCase {
    private var store: TimecardStore!

    override func setUp() {
        super.setUp()
        store = TimecardStore(storage: InMemoryTimecardStorage())
    }

    // MARK: Color (per top-level group)

    func testNewRootTimersGetDistinctAutoColors() {
        let a = store.addTimer(name: "A")
        let b = store.addTimer(name: "B")
        XCTAssertEqual(store.color(for: a), TimerColor.preset(forIndex: 0))
        XCTAssertEqual(store.color(for: b), TimerColor.preset(forIndex: 1))
        XCTAssertNotEqual(store.color(for: a), store.color(for: b))
    }

    func testTimersInSameFolderShareTheFolderColor() {
        let email = store.addTimer(name: "Work/Email")
        let standup = store.addTimer(name: "Work/Meetings/Standup")
        // Both inherit "Work"'s color; the second adds no new group color.
        XCTAssertEqual(store.color(for: email), store.color(for: standup))
        XCTAssertEqual(store.color(for: email), store.topLevelColor("Work"))
    }

    func testDifferentTopLevelFoldersGetDifferentColors() {
        let work = store.addTimer(name: "Work/Email")
        let personal = store.addTimer(name: "Personal/Run")
        XCTAssertNotEqual(store.color(for: work), store.color(for: personal))
    }

    func testAddTimerRespectsExplicitColorAsGroupColor() {
        let green = TimerColor(red: 0, green: 1, blue: 0)
        store.addTimer(name: "Work/Email", color: green)
        let sibling = store.addTimer(name: "Work/Calls")
        XCTAssertEqual(store.topLevelColor("Work"), green)
        XCTAssertEqual(store.color(for: sibling), green, "a later sibling inherits the group color")
    }

    func testSetTopLevelColorRecolorsWholeFolderAndPersists() {
        let email = store.addTimer(name: "Work/Email")
        let standup = store.addTimer(name: "Work/Meetings/Standup")
        let purple = TimerColor(red: 0.5, green: 0, blue: 0.5)
        store.setTopLevelColor("Work", to: purple)
        XCTAssertEqual(store.color(for: email), purple)
        XCTAssertEqual(store.color(for: standup), purple)

        // A reloaded store sees the persisted group color.
        let reloaded = TimecardStore(storage: InMemoryTimecardStorage(initial: store.data))
        XCTAssertEqual(reloaded.topLevelColor("Work"), purple)
    }

    func testRenamingTopLevelFolderKeepsItsColor() {
        store.addTimer(name: "Work/Email")
        let purple = TimerColor(red: 0.5, green: 0, blue: 0.5)
        store.setTopLevelColor("Work", to: purple)
        store.renameFolder(["Work"], to: "Job")
        XCTAssertEqual(store.topLevelColor("Job"), purple, "color follows a top-level folder rename")
        XCTAssertEqual(store.color(for: store.timers.first!), purple)
    }

    func testMovingTimerIntoFolderInheritsFolderColor() {
        store.addTimer(name: "Work/Email")
        let purple = TimerColor(red: 0.5, green: 0, blue: 0.5)
        store.setTopLevelColor("Work", to: purple)
        let lunch = store.addTimer(name: "Lunch")          // its own group
        XCTAssertNotEqual(store.color(for: lunch), purple)
        store.renameTimer(lunch.id, to: "Work/Lunch")      // move under Work
        XCTAssertEqual(store.color(for: store.timers.first { $0.id == lunch.id }!), purple)
    }

    func testMigratesPerTimerColorsIntoGroupColors() {
        // Simulate an older file: timers carry per-timer colors, no group map.
        let blue = TimerColor(red: 0, green: 0, blue: 1)
        let red = TimerColor(red: 1, green: 0, blue: 0)
        let data = TimecardData(timers: [
            TimerDefinition(name: "Work/Email", color: blue),
            TimerDefinition(name: "Work/Calls", color: red),     // ignored: first member wins
            TimerDefinition(name: "Lunch", color: red),
        ])
        let migrated = TimecardStore(storage: InMemoryTimecardStorage(initial: data))
        XCTAssertEqual(migrated.topLevelColor("Work"), blue)
        XCTAssertEqual(migrated.topLevelColor("Lunch"), red)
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

    func testANewGroupTakesAColorNoCurrentGroupHas() {
        let store = TimecardStore(storage: InMemoryTimecardStorage())
        let a = store.addTimer(name: "A"), b = store.addTimer(name: "B")
        store.addTimer(name: "C")
        // Renames leave the old names' colors remembered (for old runs in
        // History); they must not use up the palette or cause a repeat.
        for name in ["B1", "B2", "B3", "B4", "B5", "B6", "B7", "B8", "B9", "B10", "B11", "B12"] {
            XCTAssertTrue(store.renameTimer(b.id, to: "Folder/" + name))
        }
        let d = store.addTimer(name: "D")
        let inUse = ["A", "Folder", "C"].map { store.topLevelColor($0) }
        XCTAssertFalse(inUse.contains(store.color(for: d)), "D is told apart from every group on screen")
        XCTAssertEqual(Set(inUse + [store.color(for: d)]).count, 4)
        XCTAssertEqual(store.color(for: a), TimerColor.presets[0])
    }

    func testRenamingATimerToTheNameItHasSavesNothing() {
        let storage = InMemoryTimecardStorage()
        let store = TimecardStore(storage: storage)
        let timer = store.addTimer(name: "Work/Email")
        let saves = storage.saveCount
        XCTAssertTrue(store.renameTimer(timer.id, to: " Work / Email "))
        XCTAssertEqual(storage.saveCount, saves)
    }
}
