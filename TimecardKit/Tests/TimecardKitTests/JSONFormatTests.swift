import Combine
import XCTest
@testable import TimecardKit

/// The shape of the file as written (schema version 3): the version first,
/// members in a fixed order, a color only on top-level nodes; and reading
/// files of this and of earlier versions.
final class JSONFormatTests: XCTestCase {
    private let created = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let red = TimerColor(red: 1, green: 0, blue: 0)
    private let green = TimerColor(red: 0, green: 1, blue: 0)
    private let teal = TimerColor(red: 0.1, green: 0.6, blue: 0.7)

    private func leaf(_ label: String, color: TimerColor = .default) -> TimerNode {
        TimerNode(label: label, kind: .leaf, createdAt: created, color: color)
    }
    private func folder(_ label: String, _ children: [TimerNode], kind: TimerNode.Kind = .or) -> TimerNode {
        TimerNode(label: label, kind: kind, children: children, createdAt: created)
    }

    /// Work (a folder with a subfolder), School (pick one from each), Lunch (a
    /// root timer); one combination, one run, a running timer.
    private func sample() -> TimecardData {
        let email = leaf("Email"), standup = leaf("Standup"), lunch = leaf("Lunch")
        let cse = leaf("CSE 312"), lecture = leaf("lecture")
        let tree = TimerTree(roots: [
            folder("Work", [email, folder("Meetings", [standup])]),
            folder("School", [folder("class", [cse]), folder("activity", [lecture])], kind: .and),
            lunch,
        ])
        let combination = TimerCombination(leaves: [cse.id, lecture.id], createdAt: created)
        return TimecardData(
            tree: tree,
            combinations: [combination],
            entries: [TimeEntry(timerID: email.id, timerName: "Work/Email",
                                startedAt: created.addingTimeInterval(60.25), stoppedAt: created.addingTimeInterval(3600.5))],
            activeRun: ActiveRun(timerID: combination.id, timerName: "School/CSE 312/lecture",
                                 startedAt: created.addingTimeInterval(7200)),
            topLevelColors: ["Work": red, "School": green, "Lunch": teal, "Gone": .default]
        )
    }

    private func text(_ data: TimecardData) throws -> String {
        String(decoding: try data.encodedJSON(), as: UTF8.self)
    }

    private func object(_ data: TimecardData) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data.encodedJSON()) as? [String: Any])
    }

    /// The keys of the JSON object that starts at the first `{` at or after
    /// `marker`, in the order they are written.
    private func keys(in text: String, after marker: String) throws -> [String] {
        let start = try XCTUnwrap(text.range(of: marker)).lowerBound
        let open = try XCTUnwrap(text[start...].firstIndex(of: "{"))
        var depth = 0, keys: [String] = [], index = open
        while index < text.endIndex {
            let character = text[index]
            if character == "{" || character == "[" { depth += 1 }
            if character == "}" || character == "]" {
                depth -= 1
                if depth == 0 { break }
            }
            if character == "\"" {
                let close = try XCTUnwrap(text[text.index(after: index)...].firstIndex(of: "\""))
                let after = text[text.index(after: close)...]
                if depth == 1, after.hasPrefix(":") { keys.append(String(text[text.index(after: index)..<close])) }
                index = close
            }
            index = text.index(after: index)
        }
        return keys
    }

    // MARK: Order

    func testTheVersionIsTheFirstThingInTheFile() throws {
        let written = try text(sample())
        XCTAssertTrue(written.hasPrefix("{\n  \"schemaVersion\": 3,\n"), String(written.prefix(60)))
        XCTAssertEqual(TimecardData.currentSchemaVersion, 3)
    }

    func testTheDocumentsMembersAreInAFixedOrderWithTheRunsLast() throws {
        XCTAssertEqual(try keys(in: text(sample()), after: "{"),
                       ["schemaVersion", "tree", "combinations", "timers", "topLevelColors", "activeRun", "entries"])
        var idle = sample()
        idle.activeRun = nil
        XCTAssertEqual(try keys(in: text(idle), after: "{"),
                       ["schemaVersion", "tree", "combinations", "timers", "topLevelColors", "entries"])
    }

    func testANodeIsWrittenIdLabelKindCreatedAtThenItsChildren() throws {
        let written = try text(sample())
        XCTAssertEqual(try keys(in: written, after: "\"tree\""),
                       ["id", "label", "kind", "createdAt", "color", "children"], "a top-level folder")
        XCTAssertEqual(try keys(in: written, after: "\"children\""),
                       ["id", "label", "kind", "createdAt"], "a timer inside it")
        // Meetings: a folder below the top level.
        let meetings = try XCTUnwrap(written.range(of: "\"label\": \"Meetings\""))
        let before = try XCTUnwrap(written[..<meetings.lowerBound].lastIndex(of: "{"))
        XCTAssertEqual(try keys(in: String(written[before...]), after: "{"),
                       ["id", "label", "kind", "createdAt", "children"])
    }

    func testTheOtherObjectsAreInAFixedOrderToo() throws {
        let written = try text(sample())
        XCTAssertEqual(try keys(in: written, after: "\"combinations\""), ["id", "leaves", "createdAt"])
        XCTAssertEqual(try keys(in: written, after: "\"timers\""), ["id", "name", "createdAt"], "Work/Email: not top level")
        XCTAssertEqual(try keys(in: written, after: "\"activeRun\""), ["id", "timerID", "timerName", "startedAt"])
        XCTAssertEqual(try keys(in: written, after: "\"entries\""), ["id", "timerID", "timerName", "startedAt", "stoppedAt"])
        XCTAssertEqual(try keys(in: written, after: "\"topLevelColors\""), ["Gone", "Lunch", "School", "Work"], "by name")
        XCTAssertEqual(try keys(in: written, after: "\"Gone\""), ["red", "green", "blue"])
    }

    func testWritingIsStable() throws {
        let data = sample()
        XCTAssertEqual(try data.encodedJSON(), try data.encodedJSON())
    }

    // MARK: Color only at the top level

    private func colorCount(_ nodes: [[String: Any]], depth: Int = 0) -> (top: Int, below: Int) {
        var top = 0, below = 0
        for node in nodes {
            if node["color"] != nil { if depth == 0 { top += 1 } else { below += 1 } }
            let inner = colorCount(node["children"] as? [[String: Any]] ?? [], depth: depth + 1)
            top += inner.top
            below += inner.below
        }
        return (top, below)
    }

    func testOnlyTopLevelNodesHaveAColor() throws {
        let document = try object(sample())
        let nodes = try XCTUnwrap(document["tree"] as? [[String: Any]])
        let count = colorCount(nodes)
        XCTAssertEqual(count.top, 3, "Work, School and Lunch")
        XCTAssertEqual(count.below, 0)
        XCTAssertEqual((nodes[0]["color"] as? [String: Double])?["red"], 1, "Work's is the group's color")
        XCTAssertEqual((nodes[2]["color"] as? [String: Double])?["blue"], 0.7, "a root timer is a top-level node")
    }

    func testOnlyTopLevelTimersHaveAColorInTheFlatList() throws {
        let timers = try XCTUnwrap(try object(sample())["timers"] as? [[String: Any]])
        XCTAssertEqual(timers.map { $0["name"] as? String },
                       ["Work/Email", "Work/Meetings/Standup", "School/CSE 312/lecture", "Lunch"])
        XCTAssertEqual(timers.map { $0["color"] != nil }, [false, false, false, true])
    }

    func testALeafHasNoChildrenMember() throws {
        let nodes = try XCTUnwrap(try object(sample())["tree"] as? [[String: Any]])
        XCTAssertNil(nodes[2]["children"], "Lunch")
        XCTAssertNotNil(nodes[0]["children"])
    }

    // MARK: Nothing is lost

    func testADocumentReadsBackExactlyAsItWas() throws {
        let data = sample()
        XCTAssertEqual(try JSONDecoder().decode(TimecardData.self, from: data.encodedJSON()), data)
        // Through any other encoder too: the same content, in that encoder's order.
        XCTAssertEqual(try JSONDecoder().decode(TimecardData.self, from: JSONEncoder().encode(data)), data)
    }

    func testDatesAndNamesSurviveExactly() throws {
        let odd = "He said \"hi\" \\ tab\there\nnew line / slash é 日本 \u{1}"
        let timer = leaf(odd)
        let start = Date(timeIntervalSinceReferenceDate: 812_345_678.123456)
        let data = TimecardData(
            tree: TimerTree(roots: [timer]),
            entries: [TimeEntry(timerID: timer.id, timerName: odd, startedAt: start,
                                stoppedAt: Date(timeIntervalSinceReferenceDate: 812_345_700))]
        )
        let written = try text(data)
        let back = try JSONDecoder().decode(TimecardData.self, from: Data(written.utf8))
        XCTAssertEqual(back, data)
        XCTAssertEqual(back.entries[0].startedAt.timeIntervalSinceReferenceDate, 812_345_678.123456)
        XCTAssertTrue(written.contains("\"stoppedAt\": 812345700\n"), "a whole number of seconds has no .0")
        XCTAssertFalse(written.contains("\\/"), "a path keeps its slashes")
        XCTAssertNotNil(try JSONSerialization.jsonObject(with: Data(written.utf8)), "and it is JSON anyone can read")
    }

    func testAColorStillHeldByATimerBecomesItsGroupsColor() throws {
        // A document not yet through the store: per-timer colors, no group colors.
        let data = TimecardData(timers: [
            TimerDefinition(name: "Work/Email", color: red, createdAt: created),
            TimerDefinition(name: "Work/Focus", color: green, createdAt: created),
            TimerDefinition(name: "Lunch", color: teal, createdAt: created),
            TimerDefinition(name: "Plain", createdAt: created),
        ])
        let back = try JSONDecoder().decode(TimecardData.self, from: data.encodedJSON())
        XCTAssertEqual(back.topLevelColors, ["Work": red, "Lunch": teal],
                       "what the store would have chosen: the group's first timer's color; none where there was none")
        XCTAssertFalse(back.tree.hasNodeColors)
        XCTAssertEqual(back.timers.map(\.name), data.timers.map(\.name))
        XCTAssertEqual(back.timers.map(\.id), data.timers.map(\.id))
    }

    // MARK: Reading

    func testInAVersion3FileATopLevelNodesColorIsItsGroupsColor() throws {
        // As after a hand edit: the node says green, the list still says red.
        var document = try object(sample())
        var nodes = try XCTUnwrap(document["tree"] as? [[String: Any]])
        nodes[0]["color"] = ["red": 0, "green": 1, "blue": 0]
        // A color put on a node below the top level means nothing.
        var children = try XCTUnwrap(nodes[0]["children"] as? [[String: Any]])
        children[0]["color"] = ["red": 0.5, "green": 0.5, "blue": 0.5]
        nodes[0]["children"] = children
        document["tree"] = nodes
        let read = try JSONDecoder().decode(TimecardData.self, from: JSONSerialization.data(withJSONObject: document))
        XCTAssertEqual(read.topLevelColors["Work"], green)
        XCTAssertEqual(read.topLevelColors["Gone"], .default, "colors of names no longer in the tree are kept")
        XCTAssertFalse(read.tree.hasNodeColors)
    }

    /// A version 2 file: every node carries a leftover color, and the group
    /// colors are in `topLevelColors`.
    private func version2File() throws -> (raw: Data, emailID: UUID) {
        let email = leaf("Email", color: teal)
        var work = folder("Work", [email])
        work.color = green      // leftover: not the group's color
        // (A node encoded by itself still writes its color, as version 2 did.)
        let nodes: Any = try JSONSerialization.jsonObject(with: try JSONEncoder().encode([work]))
        let document: [String: Any] = [
            "schemaVersion": 2,
            "tree": nodes,
            "combinations": [],
            "entries": [],
            "topLevelColors": ["Work": ["red": 1, "green": 0, "blue": 0]],
        ]
        return (try JSONSerialization.data(withJSONObject: document), email.id)
    }

    func testInAVersion2FileTheGroupColorsAreTheOnesListed() throws {
        let file = try version2File()
        let read = try JSONDecoder().decode(TimecardData.self, from: file.raw)
        XCTAssertEqual(read.schemaVersion, 2)
        XCTAssertEqual(read.topLevelColors, ["Work": red], "the nodes' leftover colors don't override it")
        XCTAssertEqual(read.timers.map(\.id), [file.emailID])
    }

    func testOpeningAVersion2FileKeepsACopyAndSavesVersion3() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("json-format-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("timecard.json")
        let file = try version2File()
        try file.raw.write(to: url)

        let store = TimecardStore(storage: FileTimecardStorage(url: url))
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.color(for: try XCTUnwrap(store.timers.first)), red)

        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        let copy = try XCTUnwrap(names.first { $0.hasPrefix("timecard-v2-") }, "\(names)")
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(copy)), file.raw, "the old file, untouched")

        let saved = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        XCTAssertTrue(saved.hasPrefix("{\n  \"schemaVersion\": 3,"))
        let nodes = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(saved.utf8)) as? [String: Any])?["tree"] as? [[String: Any]])
        XCTAssertEqual(colorCount(nodes).below, 0)
        XCTAssertEqual((nodes[0]["color"] as? [String: Double])?["red"], 1)

        // What is in memory is what a re-read of the file gives: nothing to redraw.
        var publishes = 0
        let watching = store.objectWillChange.sink { publishes += 1 }
        XCTAssertTrue(store.reload())
        XCTAssertEqual(publishes, 0)
        watching.cancel()
    }

    func testAVersion1FileStillGetsItsColorsFromItsTimers() throws {
        let id = UUID()
        let v1 = Data(#"""
        {"schemaVersion":1,
         "timers":[{"id":"\#(id.uuidString)","name":"Work/Email","createdAt":700000000,
                    "color":{"red":0.1,"green":0.6,"blue":0.7}}],
         "entries":[]}
        """#.utf8)
        let storage = InMemoryTimecardStorage(initial: try JSONDecoder().decode(TimecardData.self, from: v1))
        let store = TimecardStore(storage: storage)
        XCTAssertEqual(store.topLevelColor("Work"), teal)
        XCTAssertEqual(storage.keptCopies, ["v1"])
        // And it stays that way through the new format.
        let back = try JSONDecoder().decode(TimecardData.self, from: storage.stored.encodedJSON())
        XCTAssertEqual(back.topLevelColors["Work"], teal)
        XCTAssertEqual(back, storage.stored)
    }

    func testAFileFromALaterVersionIsRefused() {
        let later = Data(#"{"schemaVersion":4,"tree":[]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(TimecardData.self, from: later)) { error in
            XCTAssertEqual(error as? TimecardDataError, .newerSchema(found: 4, supported: 3))
        }
    }

    func testAFlatListWithoutATreeIsStillRead() throws {
        // What the Toggl scripts write: the version of the file they started
        // from, a flat list of timers, no tree.
        let id = UUID()
        let flat = Data(#"""
        {"schemaVersion":3,
         "timers":[{"id":"\#(id.uuidString)","name":"school/admin","createdAt":700000000}],
         "entries":[],
         "topLevelColors":{"school":{"red":0,"green":1,"blue":0}}}
        """#.utf8)
        let read = try TimecardData.decodeBackup(from: flat)
        XCTAssertEqual(read.timers.map(\.name), ["school/admin"])
        XCTAssertEqual(read.timers.map(\.id), [id])
        XCTAssertEqual(read.topLevelColors["school"], green)
    }
}
