import XCTest
@testable import TimecardKit

final class TimerPathTests: XCTestCase {
    func testParsesSimpleName() {
        let path = TimerPath("Lunch")
        XCTAssertEqual(path.components, ["Lunch"])
        XCTAssertEqual(path.displayName, "Lunch")
        XCTAssertTrue(path.folderComponents.isEmpty)
        XCTAssertTrue(path.isAtRoot)
        XCTAssertEqual(path.rawValue, "Lunch")
    }

    func testParsesNestedPath() {
        let path = TimerPath("Work/Meetings/Standup")
        XCTAssertEqual(path.components, ["Work", "Meetings", "Standup"])
        XCTAssertEqual(path.displayName, "Standup")
        XCTAssertEqual(path.folderComponents, ["Work", "Meetings"])
        XCTAssertFalse(path.isAtRoot)
    }

    func testNormalizesWhitespaceAndEmptySegments() {
        let path = TimerPath("  Work / / Standup ")
        XCTAssertEqual(path.components, ["Work", "Standup"])
        XCTAssertEqual(path.rawValue, "Work/Standup")
    }

    func testEmptyAndSlashOnlyInputs() {
        XCTAssertTrue(TimerPath("").isEmpty)
        XCTAssertTrue(TimerPath("   ").isEmpty)
        XCTAssertTrue(TimerPath("///").isEmpty)
        XCTAssertEqual(TimerPath("").displayName, "")
    }

    func testComponentsInitNormalizes() {
        let path = TimerPath(components: [" Work ", "", "Standup"])
        XCTAssertEqual(path.components, ["Work", "Standup"])
    }
}

/// Folder structure derived from timer definitions.
final class FolderContentsTests: XCTestCase {
    private func store(_ names: [String]) -> TimecardStore {
        let store = TimecardStore(storage: InMemoryTimecardStorage())
        for name in names { store.addTimer(name: name) }
        return store
    }

    func testRootContents() {
        let s = store(["Lunch", "Work/Email", "Work/Meetings/Standup", "Personal/Run"])
        let root = s.contents(ofFolder: [])
        XCTAssertEqual(root.subfolders, ["Work", "Personal"])     // first-appearance order
        XCTAssertEqual(root.timers.map(\.displayName), ["Lunch"]) // only the root timer
    }

    func testNestedFolderContents() {
        let s = store(["Work/Email", "Work/Lunch", "Work/Meetings/Standup", "Work/Meetings/1:1"])
        let work = s.contents(ofFolder: ["Work"])
        XCTAssertEqual(work.subfolders, ["Meetings"])
        XCTAssertEqual(work.timers.map(\.displayName), ["Email", "Lunch"])

        let meetings = s.contents(ofFolder: ["Work", "Meetings"])
        XCTAssertTrue(meetings.subfolders.isEmpty)
        XCTAssertEqual(meetings.timers.map(\.displayName), ["Standup", "1:1"])
    }

    func testEmptyFolderListing() {
        let s = store(["Work/Email"])
        let nonexistent = s.contents(ofFolder: ["Nope"])
        XCTAssertTrue(nonexistent.isEmpty)
    }

    /// `items` interleaves subfolders and direct timers in first-appearance
    /// order (a subfolder appears at its earliest contained timer).
    func testItemsInterleaveFoldersAndTimers() {
        let s = store(["Lunch", "Work/Email", "Work/Meetings/Standup", "Personal/Run"])
        XCTAssertEqual(labels(s.contents(ofFolder: []).items), ["Lunch", "📁Work", "📁Personal"])
    }
}

/// Reordering the immediate children of a folder — folders and timers as peers.
final class FolderReorderTests: XCTestCase {
    private func store(_ names: [String]) -> TimecardStore {
        let store = TimecardStore(storage: InMemoryTimecardStorage())
        for name in names { store.addTimer(name: name) }
        return store
    }

    func testMoveFolderAheadOfTimer() {
        let s = store(["A", "Work/X", "B", "Personal/Y"])
        XCTAssertEqual(labels(s.contents(ofFolder: []).items), ["A", "📁Work", "B", "📁Personal"])

        s.moveItems(inFolder: [], fromOffsets: IndexSet(integer: 1), toOffset: 0) // Work → front
        XCTAssertEqual(labels(s.contents(ofFolder: []).items), ["📁Work", "A", "B", "📁Personal"])
    }

    /// The whole point of the feature: a folder's position is independent of
    /// where its earliest timer sits, so it can be dragged past later timers.
    func testFolderPositionIsIndependentOfEarliestLeaf() {
        let s = store(["Work/Email", "Lunch", "Dinner"])
        XCTAssertEqual(labels(s.contents(ofFolder: []).items), ["📁Work", "Lunch", "Dinner"])

        s.moveItems(inFolder: [], fromOffsets: IndexSet(integer: 0), toOffset: 3) // Work → end
        XCTAssertEqual(labels(s.contents(ofFolder: []).items), ["Lunch", "Dinner", "📁Work"])
    }

    /// A folder moves as a whole block (its internal order preserved), and the
    /// other folder is untouched.
    func testFolderMovesAsBlock() {
        let s = store(["Work/A", "Work/B", "Solo", "Group/C", "Group/D"])
        XCTAssertEqual(labels(s.contents(ofFolder: []).items), ["📁Work", "Solo", "📁Group"])

        s.moveItems(inFolder: [], fromOffsets: IndexSet(integer: 2), toOffset: 0) // Group → front
        XCTAssertEqual(labels(s.contents(ofFolder: []).items), ["📁Group", "📁Work", "Solo"])
        XCTAssertEqual(labels(s.contents(ofFolder: ["Group"]).items), ["C", "D"])
        XCTAssertEqual(labels(s.contents(ofFolder: ["Work"]).items), ["A", "B"])
    }

    /// Reordering inside one folder never disturbs its parent's order or a
    /// sibling folder's contents.
    func testReorderInsideFolderIsLocal() {
        let s = store(["Z", "Folder/a", "Folder/b", "Other/c"])
        s.moveItems(inFolder: [], fromOffsets: IndexSet(integer: 1), toOffset: 0) // Folder → front
        XCTAssertEqual(labels(s.contents(ofFolder: []).items), ["📁Folder", "Z", "📁Other"])

        s.moveItems(inFolder: ["Folder"], fromOffsets: IndexSet(integer: 1), toOffset: 0) // b → before a
        XCTAssertEqual(labels(s.contents(ofFolder: ["Folder"]).items), ["b", "a"])
        // Parent order and the sibling folder are unchanged.
        XCTAssertEqual(labels(s.contents(ofFolder: []).items), ["📁Folder", "Z", "📁Other"])
        XCTAssertEqual(labels(s.contents(ofFolder: ["Other"]).items), ["c"])
    }

    func testMoveWithUnchangedOrderIsNoOp() {
        let s = store(["A", "Work/X", "B"])
        let before = s.timers
        s.moveItems(inFolder: [], fromOffsets: IndexSet(integer: 0), toOffset: 0)
        XCTAssertEqual(s.timers, before)
    }

    func testMoveInEmptyFolderIsNoOp() {
        let s = store(["A"])
        let before = s.timers
        s.moveItems(inFolder: ["Nope"], fromOffsets: IndexSet(integer: 0), toOffset: 0)
        XCTAssertEqual(s.timers, before)
    }
}

/// Renders a folder's items as readable labels: timers as their leaf name,
/// subfolders prefixed with 📁.
private func labels(_ items: [FolderItem]) -> [String] {
    items.map {
        switch $0 {
        case .subfolder(let name): return "📁\(name)"
        case .timer(let timer): return timer.displayName
        }
    }
}
