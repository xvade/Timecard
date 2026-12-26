import XCTest
@testable import TimecardKit

/// ``TimecardStore`` on the and-or tree: reading older files, timers made
/// through "and" nodes, and the tree-editing operations.
final class TreeStoreTests: XCTestCase {
    private var clock = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var storage: InMemoryTimecardStorage!
    private var store: TimecardStore!

    override func setUp() {
        super.setUp()
        storage = InMemoryTimecardStorage()
        store = TimecardStore(storage: storage, now: { [unowned self] in self.clock })
    }

    /// school = (CSE 312 | MATH 126) AND (lecture | homework), built through the
    /// store's own editing calls. Returns the ids needed to pick through it.
    private func makeSchool() throws -> (school: UUID, classes: UUID, activities: UUID,
                                         cse: UUID, math: UUID, lecture: UUID, homework: UUID) {
        let school = try XCTUnwrap(store.addNode(label: "school", kind: .and, under: nil))
        let classes = try XCTUnwrap(store.addNode(label: "class", kind: .or, under: school.id))
        let activities = try XCTUnwrap(store.addNode(label: "activity", kind: .or, under: school.id))
        let cse = try XCTUnwrap(store.addNode(label: "CSE 312", kind: .leaf, under: classes.id))
        let math = try XCTUnwrap(store.addNode(label: "MATH 126", kind: .leaf, under: classes.id))
        let lecture = try XCTUnwrap(store.addNode(label: "lecture", kind: .leaf, under: activities.id))
        let homework = try XCTUnwrap(store.addNode(label: "homework", kind: .leaf, under: activities.id))
        return (school.id, classes.id, activities.id, cse.id, math.id, lecture.id, homework.id)
    }

    // MARK: Older files

    func testAVersion1FileBecomesATreeWithTheSameTimers() throws {
        let work = UUID(), lunch = UUID()
        let v1 = Data("""
        {"schemaVersion":1,
         "timers":[{"id":"\(work.uuidString)","name":"Work/Email","createdAt":1000},
                   {"id":"\(lunch.uuidString)","name":"Lunch","createdAt":2000}],
         "entries":[{"id":"\(UUID().uuidString)","timerID":"\(work.uuidString)","timerName":"Work/Email","startedAt":5000,"stoppedAt":9000}],
         "topLevelColors":{}}
        """.utf8)
        let data = try JSONDecoder().decode(TimecardData.self, from: v1)
        XCTAssertEqual(data.schemaVersion, 1)
        XCTAssertEqual(data.timers.map(\.name), ["Work/Email", "Lunch"])
        XCTAssertEqual(data.timers.map(\.id), [work, lunch])
        XCTAssertEqual(data.tree.roots.map(\.kind), [.or, .leaf])
        XCTAssertEqual(data.entries.count, 1)
    }

    func testOpeningAVersion1FileKeepsACopyThenSavesTheNewShape() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tree-upgrade-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("timecard.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let id = UUID()
        let v1 = Data(#"{"schemaVersion":1,"timers":[{"id":"\#(id.uuidString)","name":"Work/Email","createdAt":1000}],"topLevelColors":{"Work":{"red":1,"green":0,"blue":0}}}"#.utf8)
        try v1.write(to: url)

        let store = TimecardStore(storage: FileTimecardStorage(url: url))
        XCTAssertNil(store.loadError)
        XCTAssertNil(store.lastSaveError)
        XCTAssertEqual(store.timers.map(\.id), [id])

        let files = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path).sorted()
        XCTAssertEqual(files.count, 2, "\(files)")
        let copy = try XCTUnwrap(files.first { $0.hasPrefix("timecard-v1-") })
        XCTAssertEqual(try Data(contentsOf: url.deletingLastPathComponent().appendingPathComponent(copy)), v1,
                       "the copy is the old file, byte for byte")

        let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        XCTAssertEqual(saved?["schemaVersion"] as? Int, TimecardData.currentSchemaVersion)
        XCTAssertNotNil(saved?["tree"])
        XCTAssertEqual((saved?["timers"] as? [[String: Any]])?.first?["name"] as? String, "Work/Email",
                       "the flat list is still written for anything that reads the file without the tree")

        // Opening it again is not another upgrade.
        _ = TimecardStore(storage: FileTimecardStorage(url: url))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path).count, 2)
    }

    func testAnUpgradeIsNotAttemptedWhenTheFileCouldNotBeRead() {
        let storage = InMemoryTimecardStorage()
        storage.loadError = CocoaError(.fileReadNoPermission)
        let store = TimecardStore(storage: storage)
        XCTAssertNotNil(store.loadError)
        XCTAssertEqual(storage.keptCopies, [])
        XCTAssertEqual(storage.saveCount, 0)
    }

    func testAVersion1DocumentReadOnReloadIsUpgradedToo() throws {
        let v1 = TimecardData(schemaVersion: 1, timers: [TimerDefinition(name: "Work")],
                              topLevelColors: ["Work": .presets[0]])
        try storage.save(v1)
        XCTAssertTrue(store.reload())
        XCTAssertEqual(storage.keptCopies, ["v1"])
        XCTAssertEqual(storage.stored.schemaVersion, TimecardData.currentSchemaVersion)
        XCTAssertEqual(store.timers.map(\.name), ["Work"])
    }

    func testAFileWithATreeIgnoresItsFlatList() throws {
        let leaf = TimerNode(label: "Real", kind: .leaf)
        var document = try JSONSerialization.jsonObject(
            with: TimecardData(tree: TimerTree(roots: [leaf])).encodedJSON()) as! [String: Any]
        document["timers"] = [["id": UUID().uuidString, "name": "Stale"]]
        let decoded = try JSONDecoder().decode(TimecardData.self, from: JSONSerialization.data(withJSONObject: document))
        XCTAssertEqual(decoded.timers.map(\.name), ["Real"])
    }

    func testCombinationsRoundTripThroughTheFile() throws {
        let ids = try makeSchool()
        let timer = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        let reread = try JSONDecoder().decode(TimecardData.self, from: storage.stored.encodedJSON())
        XCTAssertEqual(reread, storage.stored)
        XCTAssertEqual(reread.timers.first { $0.id == timer.id }?.name, "school/CSE 312/lecture")
    }

    // MARK: Timers made through an "and" node

    func testChoicesUnderAnAndNodeAreNotTimers() throws {
        let ids = try makeSchool()
        XCTAssertTrue(store.timers.isEmpty)
        store.startTimer(ids.cse)
        XCTAssertNil(store.activeRun, "an option is not a timer")
    }

    func testFirstPickOfACombinationCreatesItsTimerAndStartsIt() throws {
        let ids = try makeSchool()
        XCTAssertNil(store.timer(forLeaves: [ids.cse, ids.lecture]))
        let timer = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        XCTAssertEqual(timer.name, "school/CSE 312/lecture")
        XCTAssertEqual(store.activeRun?.timerID, timer.id)
        XCTAssertEqual(store.activeRun?.timerName, "school/CSE 312/lecture")
        XCTAssertEqual(store.timers.map(\.name), ["school/CSE 312/lecture"])
        XCTAssertNotNil(storage.stored.topLevelColors["school"])
    }

    func testTheSameCombinationIsTheSameTimerEveryTime() throws {
        let ids = try makeSchool()
        let first = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        clock += 600
        let other = try XCTUnwrap(store.startTimer(forLeaves: [ids.math, ids.homework]))
        clock += 600
        let again = try XCTUnwrap(store.startTimer(forLeaves: [ids.lecture, ids.cse]))
        XCTAssertEqual(again.id, first.id)
        XCTAssertNotEqual(other.id, first.id)
        XCTAssertEqual(store.timers.count, 2)
        XCTAssertEqual(store.entries.map(\.timerID), [first.id, other.id])
    }

    func testAnIncompleteSetOfPicksStartsNothing() throws {
        let ids = try makeSchool()
        XCTAssertNil(store.startTimer(forLeaves: [ids.cse]))
        XCTAssertNil(store.startTimer(forLeaves: [ids.cse, ids.math]))
        XCTAssertNil(store.startTimer(forLeaves: []))
        XCTAssertNil(store.activeRun)
        XCTAssertTrue(storage.stored.combinations.isEmpty)
    }

    // MARK: Picking a timer for a run (the Change Timer picker)

    func testBrowseItemsAreAFoldersContentsThenAnAndNodesChoices() throws {
        let ids = try makeSchool()
        let email = store.addTimer(name: "Work/Email")
        let lunch = store.addTimer(name: "Lunch")
        let work = try XCTUnwrap(store.tree.roots.first { $0.label == "Work" })

        // The top: groups and loose timers, in the tree's order.
        XCTAssertEqual(store.browseItems(at: []).map(\.id),
                       ["group:\(ids.school.uuidString)", "group:\(work.id.uuidString)", "timer:\(lunch.id.uuidString)"])
        // A folder: its timers.
        XCTAssertEqual(store.browseItems(at: [work.id]), [.timer(email)])
        // An "and" node: the options of its first choice, then of its second.
        XCTAssertEqual(store.browseItems(at: [ids.school]).map(\.id),
                       ["choice:\(ids.cse.uuidString)", "choice:\(ids.math.uuidString)"])
        XCTAssertEqual(store.browseItems(at: [ids.school, ids.cse]).map(\.id),
                       ["choice:\(ids.lecture.uuidString)", "choice:\(ids.homework.uuidString)"])
        // Nothing more to show once the picks are complete.
        XCTAssertEqual(store.browseItems(at: [ids.school, ids.cse, ids.lecture]), [])
        // A pick that doesn't fit ends the walk where it stands.
        XCTAssertEqual(store.browseItems(at: [work.id, UUID()]), [.timer(email)])
    }

    func testMakingATimerForPicksCreatesItOnceAndStartsNothing() throws {
        let ids = try makeSchool()
        let saves = storage.saveCount
        let timer = try XCTUnwrap(store.makeTimer(forLeaves: [ids.math, ids.homework]))
        XCTAssertEqual(timer.name, "school/MATH 126/homework")
        XCTAssertNil(store.activeRun, "nothing is started")
        XCTAssertEqual(storage.stored.combinations.map(\.id), [timer.id], "the new timer is saved")
        XCTAssertEqual(storage.saveCount, saves + 1)

        // Asked again (in either order), it is the same timer, and nothing is written.
        XCTAssertEqual(store.makeTimer(forLeaves: [ids.homework, ids.math])?.id, timer.id)
        XCTAssertEqual(storage.saveCount, saves + 1)
        // Starting it from Home later uses that timer too.
        XCTAssertEqual(store.startTimer(forLeaves: [ids.math, ids.homework])?.id, timer.id)
        XCTAssertEqual(store.timers.count, 1)
    }

    func testMakingATimerForPicksThatAreNotCompleteMakesNothing() throws {
        let ids = try makeSchool()
        let lunch = store.addTimer(name: "Lunch")
        let saves = storage.saveCount
        XCTAssertNil(store.makeTimer(forLeaves: [ids.cse]))
        XCTAssertNil(store.makeTimer(forLeaves: [ids.cse, ids.math]))
        XCTAssertNil(store.makeTimer(forLeaves: []))
        XCTAssertEqual(store.makeTimer(forLeaves: [lunch.id])?.id, lunch.id, "a plain timer is itself")
        XCTAssertTrue(storage.stored.combinations.isEmpty)
        XCTAssertEqual(storage.saveCount, saves)
    }

    func testARunCanBeGivenToATimerPickedThroughAnAndNode() throws {
        let ids = try makeSchool()
        let lunch = store.addTimer(name: "Lunch")
        store.startTimer(lunch.id); clock += 600; store.stopTimer()
        store.startTimer(lunch.id); clock += 600
        let entry = try XCTUnwrap(store.entries.first)

        let timer = try XCTUnwrap(store.makeTimer(forLeaves: [ids.cse, ids.lecture]))
        store.reassignEntry(entry.id, toTimer: timer.id)
        XCTAssertEqual(store.entries.first?.timerName, "school/CSE 312/lecture")
        store.reassignActiveRun(toTimer: timer.id)
        XCTAssertEqual(store.activeRun?.timerName, "school/CSE 312/lecture")
        XCTAssertEqual(storage.stored.entries.first?.timerID, timer.id)
        XCTAssertEqual(storage.stored.activeRun?.timerID, timer.id)
    }

    func testAPlainLeafStartsAsItself() {
        let lunch = store.addTimer(name: "Lunch")
        XCTAssertEqual(store.startTimer(forLeaves: [lunch.id])?.id, lunch.id)
        XCTAssertEqual(store.activeRun?.timerID, lunch.id)
        XCTAssertTrue(storage.stored.combinations.isEmpty)
    }

    func testRenamingAChoiceRenamesItsTimersAndTheRunningOne() throws {
        let ids = try makeSchool()
        let timer = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        XCTAssertTrue(store.renameNode(ids.cse, to: "CSE 312 (algorithms)"))
        XCTAssertEqual(store.timers.first?.id, timer.id)
        XCTAssertEqual(store.timers.first?.name, "school/CSE 312 (algorithms)/lecture")
        XCTAssertEqual(store.activeRun?.timerName, "school/CSE 312 (algorithms)/lecture")
    }

    func testReorderingTheChoicesRenamesButKeepsTheTimer() throws {
        let ids = try makeSchool()
        let timer = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        store.moveChildren(of: ids.school, fromOffsets: IndexSet(integer: 1), toOffset: 0)
        XCTAssertEqual(store.timers.map(\.name), ["school/lecture/CSE 312"])
        XCTAssertEqual(store.timers.first?.id, timer.id)
        guard case .choosing(let options, _, true) = store.walk([ids.school]) else { return XCTFail() }
        XCTAssertEqual(options.map(\.label), ["lecture", "homework"])
    }

    func testRemovingAChoiceForgetsItsTimersButKeepsTheirRuns() throws {
        let ids = try makeSchool()
        let timer = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        clock += 3600
        store.removeNode(ids.cse)
        XCTAssertNil(store.activeRun, "its timer no longer exists, so it was stopped")
        XCTAssertEqual(store.entries.map(\.timerID), [timer.id])
        XCTAssertEqual(store.entries.first?.timerName, "school/CSE 312/lecture")
        XCTAssertTrue(store.timers.isEmpty)
        XCTAssertTrue(storage.stored.combinations.isEmpty)
    }

    func testDeletingACombinationTimerLeavesTheChoices() throws {
        let ids = try makeSchool()
        let timer = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        store.stopTimer()
        store.removeTimer(timer.id)
        XCTAssertTrue(store.timers.isEmpty)
        XCTAssertNotNil(store.tree.node(ids.cse))
        XCTAssertNotNil(store.tree.node(ids.lecture))
    }

    func testACombinationTimerCannotBeRenamedByPath() throws {
        let ids = try makeSchool()
        let timer = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        XCTAssertFalse(store.renameTimer(timer.id, to: "Elsewhere"))
        XCTAssertEqual(store.timers.map(\.name), ["school/CSE 312/lecture"])
    }

    func testNoTimerCanBeAddedByPathInsideAnAndNode() throws {
        _ = try makeSchool()
        XCTAssertFalse(store.canAddTimer(named: "school/extra"))
        XCTAssertFalse(store.canAddTimer(named: "school/class/CSE 333"))
        XCTAssertTrue(store.canAddTimer(named: "schoolwork"))
    }

    func testNothingIsMovedIntoAnAndNodeByPath() throws {
        let ids = try makeSchool()
        let made = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        let lunch = store.addTimer(name: "Lunch")
        store.addTimer(name: "Misc/Email")
        let before = store.tree

        XCTAssertFalse(store.renameTimer(lunch.id, to: "school/Lunch"))
        XCTAssertFalse(store.renameTimer(lunch.id, to: "school/class/Lunch"))
        XCTAssertFalse(store.renameFolder(["Misc"], to: "school/Misc"), "would become a third list")
        XCTAssertFalse(store.renameFolder(["Misc"], to: "school"), "would merge into the and node")
        XCTAssertFalse(store.renameFolder(["school", "class"], to: "activity"), "would merge two lists")
        let detached = store.addTimer(name: "school/class/CSE 333")
        XCTAssertFalse(store.timers.contains { $0.id == detached.id })

        XCTAssertEqual(store.tree, before)
        XCTAssertEqual(store.timers.map(\.name), ["school/CSE 312/lecture", "Lunch", "Misc/Email"])
        XCTAssertEqual(store.activeRun?.timerID, made.id, "the timer made through it is untouched")
    }

    func testAnAndNodeCanBeMovedWholeAndItsListsRenamed() throws {
        let ids = try makeSchool()
        let made = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        XCTAssertTrue(store.renameFolder(["school", "class"], to: "course"), "a list's label is not part of any name")
        XCTAssertTrue(store.renameFolder(["school"], to: "uw/school"))
        XCTAssertEqual(store.tree.node(ids.school)?.kind, .and)
        XCTAssertEqual(store.timers.map(\.name), ["uw/school/CSE 312/lecture"])
        XCTAssertEqual(store.timers.first?.id, made.id)
        XCTAssertEqual(store.activeRun?.timerName, "uw/school/CSE 312/lecture")
    }

    func testAnAndNodeListsTheTimersMadeThroughIt() throws {
        let ids = try makeSchool()
        let timer = try XCTUnwrap(store.startTimer(forLeaves: [ids.cse, ids.lecture]))
        XCTAssertEqual(store.contents(ofFolder: []).subfolders, ["school"])
        XCTAssertEqual(store.contents(ofFolder: ["school"]).timers.map(\.id), [timer.id])
        XCTAssertTrue(store.contents(ofFolder: ["school", "class"]).items.isEmpty)
        XCTAssertEqual(store.timers(matching: "312").map(\.id), [timer.id])
    }

    // MARK: Folder → "and"

    func testConvertingAFolderKeepsTimersIdsNamesAndTheRunningTimer() throws {
        let a = store.addTimer(name: "school/lecture/CSE 312")
        let b = store.addTimer(name: "school/lecture/MATH 126")
        let c = store.addTimer(name: "school/homework/CSE 312")
        store.startTimer(c.id)
        let school = try XCTUnwrap(store.tree.group(atLabels: ["school"]))
        XCTAssertTrue(store.canConvertFolderToAnd(school.id))
        XCTAssertTrue(store.convertFolderToAnd(school.id))

        XCTAssertEqual(Set(store.timers.map(\.id)), [a.id, b.id, c.id])
        XCTAssertEqual(Set(store.timers.map(\.name)),
                       ["school/lecture/CSE 312", "school/lecture/MATH 126", "school/homework/CSE 312"])
        XCTAssertEqual(store.activeRun?.timerID, c.id)

        // Picking the same things now reaches the same timers; a new pair makes a new one.
        guard case .choosing(let first, _, true) = store.walk([school.id]) else { return XCTFail() }
        XCTAssertEqual(first.map(\.label), ["lecture", "homework"])
        guard case .choosing(let second, _, true) = store.walk([school.id, first[0].id]) else { return XCTFail() }
        XCTAssertEqual(second.map(\.label), ["CSE 312", "MATH 126"])
        XCTAssertEqual(store.timer(forLeaves: [first[0].id, second[0].id])?.id, a.id)
        XCTAssertNil(store.timer(forLeaves: [first[1].id, second[1].id]))
        let made = try XCTUnwrap(store.startTimer(forLeaves: [first[1].id, second[1].id]))
        XCTAssertEqual(made.name, "school/homework/MATH 126")
    }

    func testAFolderWithLooseTimersCannotBeConverted() throws {
        store.addTimer(name: "Work/Email")
        store.addTimer(name: "Work/Meetings/Standup")
        let work = try XCTUnwrap(store.tree.group(atLabels: ["Work"]))
        XCTAssertFalse(store.canConvertFolderToAnd(work.id))
        XCTAssertFalse(store.convertFolderToAnd(work.id))
        XCTAssertEqual(store.tree.node(work.id)?.kind, .or)
    }

    // MARK: Node editing

    func testAddNodeRefusesDuplicateAndMultiPartLabels() throws {
        let work = try XCTUnwrap(store.addNode(label: " Work ", kind: .or, under: nil))
        XCTAssertEqual(work.label, "Work")
        XCTAssertNil(store.addNode(label: "Work", kind: .and, under: nil), "another group called Work")
        XCTAssertNil(store.addNode(label: "a/b", kind: .leaf, under: nil))
        XCTAssertNil(store.addNode(label: "  ", kind: .leaf, under: nil))
        XCTAssertNotNil(store.addNode(label: "Work", kind: .leaf, under: nil), "a timer may share a folder's name")
        let email = try XCTUnwrap(store.addNode(label: "Email", kind: .leaf, under: work.id))
        XCTAssertNil(store.addNode(label: "x", kind: .leaf, under: email.id), "a leaf has no children")
        XCTAssertEqual(store.timers.map(\.name), ["Work/Email", "Work"])
    }

    func testAnEmptyGroupMadeOnPurposeStaysAndIsAFolder() throws {
        let later = try XCTUnwrap(store.addNode(label: "Later", kind: .or, under: nil))
        store.addTimer(name: "Lunch")
        store.removeTimer(store.timers[0].id)
        XCTAssertNotNil(store.tree.node(later.id))
        XCTAssertTrue(store.folderExists(atPath: "Later"))
        XCTAssertFalse(store.canAddTimer(named: "Later"))
        XCTAssertEqual(store.contents(ofFolder: []).subfolders, ["Later"])
    }

    func testAFolderDisappearsWithItsLastTimer() {
        let email = store.addTimer(name: "Work/Meetings/Standup")
        store.removeTimer(email.id)
        XCTAssertTrue(store.tree.isEmpty)
    }

    func testRenameNodeCarriesATopLevelColor() throws {
        store.addTimer(name: "Work/Email", color: .presets[3])
        let work = try XCTUnwrap(store.tree.group(atLabels: ["Work"]))
        XCTAssertTrue(store.renameNode(work.id, to: "Job"))
        XCTAssertEqual(store.timers.map(\.name), ["Job/Email"])
        XCTAssertEqual(store.color(for: store.timers[0]), .presets[3])
        XCTAssertFalse(store.renameNode(work.id, to: "a/b"))
    }

    func testTurningAnOrNodeIntoAndStopsATimerThatNoLongerExists() throws {
        let email = store.addTimer(name: "Work/Email")
        store.startTimer(email.id)
        clock += 600
        let work = try XCTUnwrap(store.tree.group(atLabels: ["Work"]))
        XCTAssertTrue(store.setNodeKind(work.id, to: .and))
        XCTAssertNil(store.activeRun)
        XCTAssertEqual(store.entries.map(\.timerName), ["Work/Email"])
        XCTAssertTrue(store.timers.isEmpty, "Email is now the only option of an and node, not a timer")
        // Back to "or": the leaf is the same timer as before.
        XCTAssertTrue(store.setNodeKind(work.id, to: .or))
        XCTAssertEqual(store.timers.map(\.id), [email.id])
    }

    func testMoveChildrenIgnoresOffsetsOutsideTheList() {
        store.addTimer(name: "A"); store.addTimer(name: "B")
        let saves = storage.saveCount
        store.moveChildren(of: nil, fromOffsets: IndexSet(integer: 5), toOffset: 0)
        store.moveChildren(of: UUID(), fromOffsets: IndexSet(integer: 0), toOffset: 1)
        XCTAssertEqual(store.timers.map(\.name), ["A", "B"])
        XCTAssertEqual(storage.saveCount, saves)
        store.moveChildren(of: nil, fromOffsets: IndexSet(integer: 1), toOffset: 0)
        XCTAssertEqual(store.timers.map(\.name), ["B", "A"])
    }

    func testRenamingAFolderInPlaceKeepsItsPositionAndKind() throws {
        let ids = try makeSchool()
        store.addTimer(name: "Lunch")
        XCTAssertTrue(store.renameFolder(["school"], to: "uni"))
        XCTAssertEqual(store.tree.roots.map(\.label), ["uni", "Lunch"])
        XCTAssertEqual(store.tree.node(ids.school)?.kind, .and)
    }
}
