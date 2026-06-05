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
}
