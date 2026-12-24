import XCTest
@testable import TimecardKit

/// The focus log (the mood log's twin) and the med log, whose latest entry can
/// be corrected.
final class FocusAndMedLogTests: XCTestCase {
    private var directory: URL!
    private var focus: FocusLog!
    private var meds: MedLog!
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
        focus = FocusLog(url: directory.appendingPathComponent("focus.csv"), dateFormatter: utc)
        meds = MedLog(url: directory.appendingPathComponent("meds.csv"), dateFormatter: utc)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func contents(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    // MARK: Focus

    func testFocusValuesRunFromMinusFiveToFive() {
        XCTAssertEqual(FocusLog.values, [-5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5])
    }

    func testFocusAppendWritesItsOwnFileWithHeader() throws {
        try focus.append(FocusEntry(time: t0, value: -3))
        try focus.append(FocusEntry(time: t0.addingTimeInterval(60), value: 5))
        XCTAssertEqual(try contents(focus.url), """
        time,focus
        2023-11-14T22:13:20Z,-3
        2023-11-14T22:14:20Z,5

        """)
        XCTAssertEqual(focus.lastEntry(), FocusEntry(time: t0.addingTimeInterval(60), value: 5))
    }

    func testFocusRejectsValuesOutsideTheScale() throws {
        try focus.append(FocusEntry(time: t0, value: 6))
        try focus.append(FocusEntry(time: t0, value: -6))
        XCTAssertFalse(FileManager.default.fileExists(atPath: focus.url.path))
        XCTAssertNil(focus.lastEntry())
    }

    func testFocusRowRoundTripsAndRejectsGarbage() {
        let entry = FocusEntry(time: t0, value: 2)
        XCTAssertEqual(FocusCSV.entry(fromRow: FocusCSV.row(for: entry, dateFormatter: utc), dateFormatter: utc), entry)
        XCTAssertNil(FocusCSV.entry(fromRow: "yesterday,2", dateFormatter: utc))
        XCTAssertNil(FocusCSV.entry(fromRow: "2023-11-14T22:13:20Z,high", dateFormatter: utc))
        XCTAssertNil(FocusCSV.entry(fromRow: "2023-11-14T22:13:20Z,2,extra", dateFormatter: utc))
    }

    // MARK: Meds

    func testDosesOffered() {
        XCTAssertEqual(MedLog.doses, [0, 40, 50])
    }

    func testMedAppendWritesHeaderThenTimeAndDose() throws {
        try meds.append(MedEntry(time: t0, doseMilligrams: 40))
        try meds.append(MedEntry(time: t0.addingTimeInterval(86_400), doseMilligrams: 0))
        XCTAssertEqual(try contents(meds.url), """
        time,dose_mg
        2023-11-14T22:13:20Z,40
        2023-11-15T22:13:20Z,0

        """)
        XCTAssertEqual(meds.lastEntry(), MedEntry(time: t0.addingTimeInterval(86_400), doseMilligrams: 0))
    }

    func testMedRejectsADoseThatIsNotOffered() throws {
        try meds.append(MedEntry(time: t0, doseMilligrams: 45))
        XCTAssertNil(meds.lastEntry())
    }

    func testNothingRecordedMeansNoLastEntryAndNothingToCorrect() throws {
        XCTAssertNil(meds.lastEntry())
        XCTAssertNil(try meds.removeLast())
        XCTAssertNil(try meds.updateLast(time: t0))
        XCTAssertFalse(FileManager.default.fileExists(atPath: meds.url.path))
    }

    func testRemoveLastDeletesOnlyTheMostRecent() throws {
        try meds.append(MedEntry(time: t0, doseMilligrams: 40))
        try meds.append(MedEntry(time: t0.addingTimeInterval(3600), doseMilligrams: 50))
        XCTAssertEqual(try meds.removeLast(), MedEntry(time: t0.addingTimeInterval(3600), doseMilligrams: 50))
        XCTAssertEqual(meds.lastEntry(), MedEntry(time: t0, doseMilligrams: 40))
        XCTAssertEqual(try meds.removeLast(), MedEntry(time: t0, doseMilligrams: 40))
        XCTAssertNil(meds.lastEntry())
        XCTAssertEqual(try contents(meds.url), "time,dose_mg\n", "an emptied log keeps its header")
        // And it still takes new entries.
        try meds.append(MedEntry(time: t0, doseMilligrams: 0))
        XCTAssertEqual(try contents(meds.url), "time,dose_mg\n2023-11-14T22:13:20Z,0\n")
    }

    func testUpdateLastChangesOnlyTheTime() throws {
        try meds.append(MedEntry(time: t0, doseMilligrams: 40))
        try meds.append(MedEntry(time: t0.addingTimeInterval(3600), doseMilligrams: 50))
        let updated = try meds.updateLast(time: t0.addingTimeInterval(1800))
        XCTAssertEqual(updated, MedEntry(time: t0.addingTimeInterval(1800), doseMilligrams: 50))
        XCTAssertEqual(try contents(meds.url), """
        time,dose_mg
        2023-11-14T22:13:20Z,40
        2023-11-14T22:43:20Z,50

        """)
    }

    func testUpdateLastToBeforeAnEarlierDoseKeepsTheFileInTimeOrder() throws {
        try meds.append(MedEntry(time: t0, doseMilligrams: 40))
        try meds.append(MedEntry(time: t0.addingTimeInterval(3600), doseMilligrams: 50))
        try meds.updateLast(time: t0.addingTimeInterval(-3600))
        XCTAssertEqual(try contents(meds.url), """
        time,dose_mg
        2023-11-14T21:13:20Z,50
        2023-11-14T22:13:20Z,40

        """)
        XCTAssertEqual(meds.lastEntry(), MedEntry(time: t0, doseMilligrams: 40),
                       "the other dose is now the most recent")
    }

    func testAppendingAnEarlierTimeFilesItInOrder() throws {
        try meds.append(MedEntry(time: t0, doseMilligrams: 40))
        try meds.append(MedEntry(time: t0.addingTimeInterval(-60), doseMilligrams: 0))
        XCTAssertEqual(meds.lastEntry(), MedEntry(time: t0, doseMilligrams: 40))
        XCTAssertEqual(try contents(meds.url).split(separator: "\n").count, 3)
    }

    func testCorrectingNeverDropsRowsItCannotRead() throws {
        try "time,dose_mg\nsomething typed by hand\n2023-11-14T22:13:20Z,40\n"
            .write(to: meds.url, atomically: true, encoding: .utf8)
        try meds.updateLast(time: t0.addingTimeInterval(-86_400))
        XCTAssertEqual(try contents(meds.url), """
        time,dose_mg
        something typed by hand
        2023-11-13T22:13:20Z,40

        """)
        try meds.removeLast()
        XCTAssertEqual(try contents(meds.url), "time,dose_mg\nsomething typed by hand\n")
        XCTAssertNil(try meds.removeLast(), "a row that can't be read is left alone")
        XCTAssertEqual(try contents(meds.url), "time,dose_mg\nsomething typed by hand\n")
    }

    func testMedRowRejectsGarbage() {
        XCTAssertNil(MedCSV.entry(fromRow: "2023-11-14T22:13:20Z,-40", dateFormatter: utc))
        XCTAssertNil(MedCSV.entry(fromRow: "2023-11-14T22:13:20Z,forty", dateFormatter: utc))
        XCTAssertNil(MedCSV.entry(fromRow: "40", dateFormatter: utc))
    }

    // MARK: Export

    func testExportFolderIncludesFocusAndMedsWhenGiven() throws {
        try focus.append(FocusEntry(time: t0, value: 4))
        let folder = try DataExport.writeFolder(
            at: directory.appendingPathComponent("Export"),
            entries: [],
            locations: LocationLog(url: directory.appendingPathComponent("loc.csv")),
            moods: MoodLog(url: directory.appendingPathComponent("mood.csv")),
            focus: focus,
            meds: meds
        )
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(names, ["Timecard-Focus.csv", "Timecard-Locations.csv", "Timecard-Meds.csv",
                               "Timecard-Moods.csv", "Timecard-Runs.csv"])
        XCTAssertEqual(try contents(folder.appendingPathComponent("Timecard-Focus.csv")),
                       "time,focus\n2023-11-14T22:13:20Z,4\n")
        XCTAssertEqual(try contents(folder.appendingPathComponent("Timecard-Meds.csv")), "time,dose_mg\n",
                       "an empty log still exports its header")
    }
}
