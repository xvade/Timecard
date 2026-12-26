import XCTest
@testable import TimecardKit

/// The misc log: one time per press of the misc page's button, with the most
/// recent entry correctable the way the med log's is.
final class MiscLogTests: XCTestCase {
    private var directory: URL!
    private var misc: MiscLog!
    private let utc: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)   // 2023-11-14T22:13:20Z

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        misc = MiscLog(url: directory.appendingPathComponent("misc.csv"), dateFormatter: utc)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func contents() throws -> String {
        try String(contentsOf: misc.url, encoding: .utf8)
    }

    func testAppendWritesHeaderThenOneTimePerRow() throws {
        XCTAssertFalse(FileManager.default.fileExists(atPath: misc.url.path), "nothing is written until a press")
        try misc.append(MiscEntry(time: t0))
        try misc.append(MiscEntry(time: t0.addingTimeInterval(90)))
        XCTAssertEqual(try contents(), "time\n2023-11-14T22:13:20Z\n2023-11-14T22:14:50Z\n")
        XCTAssertEqual(misc.lastEntry(), MiscEntry(time: t0.addingTimeInterval(90)))
    }

    func testNothingRecordedMeansNoLastEntryAndNothingToCorrect() throws {
        XCTAssertNil(misc.lastEntry())
        XCTAssertNil(try misc.removeLast())
        XCTAssertNil(try misc.updateLast(time: t0))
        XCTAssertFalse(FileManager.default.fileExists(atPath: misc.url.path))
    }

    func testRemoveLastDeletesOnlyTheMostRecent() throws {
        try misc.append(MiscEntry(time: t0))
        try misc.append(MiscEntry(time: t0.addingTimeInterval(60)))
        XCTAssertEqual(try misc.removeLast(), MiscEntry(time: t0.addingTimeInterval(60)))
        XCTAssertEqual(try contents(), "time\n2023-11-14T22:13:20Z\n")
        XCTAssertEqual(try misc.removeLast(), MiscEntry(time: t0))
        XCTAssertEqual(try contents(), "time\n", "the header stays")
        XCTAssertNil(misc.lastEntry())
    }

    func testUpdateLastChangesTheTimeOfTheMostRecent() throws {
        try misc.append(MiscEntry(time: t0))
        try misc.append(MiscEntry(time: t0.addingTimeInterval(3600)))
        XCTAssertEqual(try misc.updateLast(time: t0.addingTimeInterval(1800)),
                       MiscEntry(time: t0.addingTimeInterval(1800)))
        XCTAssertEqual(try contents(), "time\n2023-11-14T22:13:20Z\n2023-11-14T22:43:20Z\n")
    }

    func testUpdateLastToBeforeAnEarlierPressKeepsTheFileInTimeOrder() throws {
        try misc.append(MiscEntry(time: t0))
        try misc.append(MiscEntry(time: t0.addingTimeInterval(3600)))
        try misc.updateLast(time: t0.addingTimeInterval(-3600))
        XCTAssertEqual(try contents(), "time\n2023-11-14T21:13:20Z\n2023-11-14T22:13:20Z\n")
        XCTAssertEqual(misc.lastEntry(), MiscEntry(time: t0), "the other press is now the most recent")
    }

    func testAppendingAnEarlierTimeFilesItInOrder() throws {
        try misc.append(MiscEntry(time: t0))
        try misc.append(MiscEntry(time: t0.addingTimeInterval(-60)))
        XCTAssertEqual(try contents(), "time\n2023-11-14T22:12:20Z\n2023-11-14T22:13:20Z\n")
    }

    func testCorrectingNeverDropsRowsItCannotRead() throws {
        try "time\nnot a time\n2023-11-14T22:13:20Z\n".write(to: misc.url, atomically: true, encoding: .utf8)
        try misc.updateLast(time: t0.addingTimeInterval(-7200))
        XCTAssertEqual(try contents(), "time\nnot a time\n2023-11-14T20:13:20Z\n",
                       "an unreadable row stays where it is, with the moved one after it")
        try misc.removeLast()
        XCTAssertEqual(try contents(), "time\nnot a time\n")
        XCTAssertNil(try misc.removeLast(), "a row that can't be read is not deleted")
        XCTAssertEqual(try contents(), "time\nnot a time\n")
    }

    func testRowRejectsGarbage() {
        XCTAssertNil(MiscCSV.entry(fromRow: "yesterday", dateFormatter: utc))
        XCTAssertNil(MiscCSV.entry(fromRow: "2023-11-14T22:13:20Z,40", dateFormatter: utc))
        XCTAssertNil(MiscCSV.entry(fromRow: "", dateFormatter: utc))
    }

    func testExportFolderIncludesMiscWhenGiven() throws {
        try misc.append(MiscEntry(time: t0))
        let folder = try DataExport.writeFolder(
            at: directory.appendingPathComponent("Export"),
            entries: [],
            locations: LocationLog(url: directory.appendingPathComponent("loc.csv")),
            moods: MoodLog(url: directory.appendingPathComponent("mood.csv")),
            focus: FocusLog(url: directory.appendingPathComponent("focus.csv")),
            meds: MedLog(url: directory.appendingPathComponent("meds.csv")),
            misc: misc
        )
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(names, ["Timecard-Focus.csv", "Timecard-Locations.csv", "Timecard-Meds.csv",
                               "Timecard-Misc.csv", "Timecard-Moods.csv", "Timecard-Runs.csv"])
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("Timecard-Misc.csv"), encoding: .utf8),
                       "time\n2023-11-14T22:13:20Z\n")
    }
}
