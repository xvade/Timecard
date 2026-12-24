import XCTest
@testable import TimecardKit

/// The and-or tree by itself: naming, walking and reshaping.
final class TimerTreeTests: XCTestCase {
    private func leaf(_ label: String) -> TimerNode { TimerNode(label: label, kind: .leaf) }
    private func or(_ label: String, _ children: [TimerNode]) -> TimerNode {
        TimerNode(label: label, kind: .or, children: children)
    }
    private func and(_ label: String, _ children: [TimerNode]) -> TimerNode {
        TimerNode(label: label, kind: .and, children: children)
    }

    // school = (CSE 312 | MATH 126) AND (lecture | homework | exam); plus admin, misc/email.
    private lazy var cse = leaf("CSE 312")
    private lazy var math = leaf("MATH 126")
    private lazy var lecture = leaf("lecture")
    private lazy var homework = leaf("homework")
    private lazy var exam = leaf("exam")
    private lazy var admin = leaf("admin")
    private lazy var email = leaf("email")
    private lazy var classes = or("class", [cse, math])
    private lazy var activities = or("activity", [lecture, homework, exam])
    private lazy var school = and("school", [classes, activities])
    private lazy var misc = or("misc", [email])
    private lazy var tree = TimerTree(roots: [school, admin, misc])

    // MARK: From a flat list

    func testBuildsOrNodesFromPathsKeepingIdsAndOrder() {
        let timers = [
            TimerDefinition(name: "Work/Email"),
            TimerDefinition(name: "Lunch"),
            TimerDefinition(name: "Work/Meetings/Standup"),
            TimerDefinition(name: "Work/Code"),
        ]
        let tree = TimerTree(timers: timers)
        XCTAssertEqual(tree.roots.map(\.label), ["Work", "Lunch"])
        XCTAssertEqual(tree.roots[0].kind, .or)
        XCTAssertEqual(tree.roots[0].children.map(\.label), ["Email", "Meetings", "Code"])
        XCTAssertEqual(tree.roots[1].id, timers[1].id)
        // Display order is depth first: a folder's timers are together.
        XCTAssertEqual(tree.timers().map(\.name), ["Work/Email", "Work/Meetings/Standup", "Work/Code", "Lunch"])
        XCTAssertEqual(Set(tree.timers().map(\.id)), Set(timers.map(\.id)))
    }

    func testATimerAndAFolderMayShareAName() {
        let tree = TimerTree(timers: [TimerDefinition(name: "Work"), TimerDefinition(name: "Work/Email")])
        XCTAssertEqual(tree.roots.map(\.kind), [.leaf, .or])
        XCTAssertEqual(tree.timers().map(\.name), ["Work", "Work/Email"])
    }

    // MARK: Names

    func testLeavesUnderAnAndNodeAreNotTimersByThemselves() {
        XCTAssertEqual(tree.timers().map(\.name), ["admin", "misc/email"])
    }

    func testACombinationIsNamedByItsPicksWithoutTheChoiceLabels() {
        let combo = TimerCombination(leaves: [cse.id, lecture.id])
        let timers = tree.timers(combinations: [combo])
        XCTAssertEqual(timers.map(\.name), ["school/CSE 312/lecture", "admin", "misc/email"])
        XCTAssertEqual(timers[0].id, combo.id)
    }

    func testACombinationFollowsTheOrderOfTheChoicesNotOfItsLeaves() {
        let combo = TimerCombination(leaves: [lecture.id, cse.id])
        XCTAssertEqual(tree.timers(combinations: [combo]).first?.name, "school/CSE 312/lecture")
        var swapped = tree
        swapped.moveChildren(of: school.id, fromOffsets: IndexSet(integer: 1), toOffset: 0)
        XCTAssertEqual(swapped.timers(combinations: [combo]).first?.name, "school/lecture/CSE 312")
    }

    func testAnIncompleteOrImpossibleCombinationIsNotATimer() {
        let onlyClass = TimerCombination(leaves: [cse.id])
        let twoClasses = TimerCombination(leaves: [cse.id, math.id, lecture.id])
        let stranger = TimerCombination(leaves: [cse.id, lecture.id, email.id])
        XCTAssertEqual(tree.timers(combinations: [onlyClass, twoClasses, stranger]).map(\.name),
                       ["admin", "misc/email"])
    }

    func testALeafDirectlyUnderAnAndNodeIsAlwaysPartOfTheName() {
        let fixed = leaf("UW")
        let tree = TimerTree(roots: [and("school", [fixed, or("class", [cse, math])])])
        let combo = TimerCombination(leaves: [fixed.id, math.id])
        XCTAssertEqual(tree.timers(combinations: [combo]).map(\.name), ["school/UW/MATH 126"])
    }

    func testNestedGroupsInsideAChoiceKeepTheirLabels() {
        let quiz = leaf("quiz")
        let graded = or("graded", [exam, quiz])
        let tree = TimerTree(roots: [and("school", [or("class", [cse]), or("activity", [lecture, graded])])])
        let combo = TimerCombination(leaves: [cse.id, quiz.id])
        XCTAssertEqual(tree.timers(combinations: [combo]).map(\.name), ["school/CSE 312/graded/quiz"])
    }

    // MARK: Walking

    func testWalkStartsWithTheRootsLeftmostFirst() {
        XCTAssertEqual(tree.walk([]), .choosing(options: [school, admin, misc], parent: nil, insideAnd: false))
    }

    func testPickingAPlainLeafCompletesAtOnce() {
        XCTAssertEqual(tree.walk([admin.id]), .complete(leaves: [admin.id], andEntryPick: nil))
    }

    func testPickingAnOrNodeShowsItsChildren() {
        XCTAssertEqual(tree.walk([misc.id]), .choosing(options: [email], parent: misc, insideAnd: false))
        XCTAssertEqual(tree.walk([misc.id, email.id]), .complete(leaves: [email.id], andEntryPick: nil))
    }

    func testPickingAnAndNodeGoesStraightToItsFirstChoiceThenTheNext() {
        XCTAssertEqual(tree.walk([school.id]),
                       .choosing(options: [cse, math], parent: classes, insideAnd: true))
        XCTAssertEqual(tree.walk([school.id, math.id]),
                       .choosing(options: [lecture, homework, exam], parent: activities, insideAnd: true))
        XCTAssertEqual(tree.walk([school.id, math.id, exam.id]),
                       .complete(leaves: [math.id, exam.id], andEntryPick: 0))
    }

    func testAnAndNodeBelowAFolderRemembersWhichPickEnteredIt() {
        let tree = TimerTree(roots: [or("uw", [school]), admin])
        XCTAssertEqual(tree.walk([tree.roots[0].id, school.id, cse.id, lecture.id]),
                       .complete(leaves: [cse.id, lecture.id], andEntryPick: 1))
    }

    func testAnAndNodeAtTheTopOfAChoiceNeedsNoExtraPick() {
        // school = class AND (kind AND place): three picks in a row.
        let home = leaf("home"), library = leaf("library")
        let inner = and("how", [or("activity", [lecture, homework]), or("place", [home, library])])
        let tree = TimerTree(roots: [and("school", [or("class", [cse]), inner])])
        XCTAssertEqual(tree.walk([tree.roots[0].id, cse.id]),
                       .choosing(options: [lecture, homework], parent: inner.children[0], insideAnd: true))
        XCTAssertEqual(tree.walk([tree.roots[0].id, cse.id, homework.id, library.id]),
                       .complete(leaves: [cse.id, homework.id, library.id], andEntryPick: 0))
        let combo = TimerCombination(leaves: [cse.id, homework.id, library.id])
        XCTAssertEqual(tree.timers(combinations: [combo]).map(\.name), ["school/CSE 312/homework/library"])
    }

    func testAPickThatIsNotOnOfferStopsTheWalkThere() {
        XCTAssertEqual(tree.walk([email.id]), .choosing(options: [school, admin, misc], parent: nil, insideAnd: false))
        XCTAssertEqual(tree.walk([school.id, lecture.id]),
                       .choosing(options: [cse, math], parent: classes, insideAnd: true))
    }

    func testFollowablePickCountStopsAtThePickThatNoLongerFits() {
        XCTAssertEqual(tree.followablePickCount([]), 0)
        XCTAssertEqual(tree.followablePickCount([school.id, math.id]), 2)
        XCTAssertEqual(tree.followablePickCount([school.id, lecture.id]), 1)
        XCTAssertEqual(tree.followablePickCount([UUID(), math.id]), 0)
        var smaller = tree
        smaller.remove(misc.id)
        XCTAssertEqual(smaller.followablePickCount([misc.id]), 0)
    }

    func testAnEmptyAndNodeCompletesWithNothingPicked() {
        let tree = TimerTree(roots: [and("empty", [])])
        XCTAssertEqual(tree.walk([tree.roots[0].id]), .complete(leaves: [], andEntryPick: 0))
        XCTAssertTrue(tree.timers(combinations: [TimerCombination(leaves: [])]).isEmpty)
    }

    // MARK: Reshaping

    func testRemoveReportsWhereTheNodeWas() {
        var tree = tree
        let removed = tree.remove(homework.id)
        XCTAssertEqual(removed?.parentID, activities.id)
        XCTAssertEqual(removed?.index, 1)
        XCTAssertEqual(tree.node(activities.id)?.children.map(\.label), ["lecture", "exam"])
        XCTAssertNil(tree.remove(homework.id))
    }

    func testPruneOnlyRemovesTheNamedEmptyGroups() {
        var tree = TimerTree(roots: [or("a", [or("b", [leaf("x")])]), or("kept empty", [])])
        let a = tree.roots[0], b = a.children[0]
        tree.remove(b.children[0].id)
        tree.pruneEmptyGroups(among: [a.id, b.id])
        XCTAssertEqual(tree.roots.map(\.label), ["kept empty"])
    }

    func testMergeJoinsGroupsWithTheSameLabel() {
        var target = [or("Meetings", [leaf("Standup")]), leaf("Email")]
        TimerTree.merge([or("Meetings", [leaf("Retro")]), leaf("Code")], into: &target)
        XCTAssertEqual(TimerTree(roots: target).timers().map(\.name),
                       ["Meetings/Standup", "Meetings/Retro", "Email", "Code"])
    }

    func testConvertingAFolderOfFoldersToAndKeepsEveryTimer() throws {
        let flat = [
            TimerDefinition(name: "school/lecture/CSE 312"),
            TimerDefinition(name: "school/lecture/MATH 126"),
            TimerDefinition(name: "school/homework/CSE 312"),
            TimerDefinition(name: "admin"),
        ]
        var tree = TimerTree(timers: flat)
        let schoolID = tree.roots[0].id
        XCTAssertTrue(tree.canConvertToAnd(schoolID))
        let made = try XCTUnwrap(tree.convertToAnd(schoolID, firstChoiceLabel: "Choice 1", secondChoiceLabel: "Choice 2"))

        let school = try XCTUnwrap(tree.node(schoolID))
        XCTAssertEqual(school.kind, .and)
        XCTAssertEqual(school.children.map(\.label), ["Choice 1", "Choice 2"])
        XCTAssertEqual(school.children[0].children.map(\.label), ["lecture", "homework"])
        XCTAssertEqual(school.children[1].children.map(\.label), ["CSE 312", "MATH 126"])
        // Same ids, same names.
        let after = tree.timers(combinations: made)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: after.map { ($0.id, $0.name) }),
                       Dictionary(uniqueKeysWithValues: flat.map { ($0.id, $0.name) }))
    }

    func testOnlyAFolderOfLeafFoldersCanBeConverted() {
        let tree = TimerTree(timers: [
            TimerDefinition(name: "Work/Email"),
            TimerDefinition(name: "Work/Meetings/Standup"),
            TimerDefinition(name: "Deep/a/b/c"),
            TimerDefinition(name: "Lunch"),
        ])
        XCTAssertFalse(tree.canConvertToAnd(tree.roots[0].id), "has a timer directly inside")
        XCTAssertFalse(tree.canConvertToAnd(tree.roots[1].id), "three levels deep")
        XCTAssertFalse(tree.canConvertToAnd(tree.roots[2].id), "a leaf")
        XCTAssertFalse(self.tree.canConvertToAnd(classes.id), "already inside an and node")
    }

    // MARK: Coding

    func testRoundTripsThroughJSON() throws {
        let raw = try JSONEncoder().encode(tree)
        XCTAssertEqual(try JSONDecoder().decode(TimerTree.self, from: raw), tree)
    }

    func testDecodingToleratesMissingOptionalFields() throws {
        let id = UUID()
        let json = Data(#"[{"id":"\#(id.uuidString)","label":"Work","kind":"or"}]"#.utf8)
        let decoded = try JSONDecoder().decode(TimerTree.self, from: json)
        XCTAssertEqual(decoded.roots.map(\.id), [id])
        XCTAssertEqual(decoded.roots[0].children, [])
    }
}
