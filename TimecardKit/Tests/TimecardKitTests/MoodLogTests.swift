import XCTest
@testable import TimecardKit

final class MoodLogTests: XCTestCase {
    private var directory: URL!
    private var log: MoodLog!
    private let utc: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        log = MoodLog(url: directory.appendingPathComponent("moods.csv"), dateFormatter: utc)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func contents(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    func testValuesRunFromMinusFiveToFive() {
        XCTAssertEqual(MoodLog.values, [-5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5])
    }

    func testAppendWritesHeaderThenTimeAndMood() throws {
        try log.append(MoodEntry(time: Date(timeIntervalSince1970: 1_700_000_000), value: -2))
        try log.append(MoodEntry(time: Date(timeIntervalSince1970: 1_700_000_060), value: 4))
        XCTAssertEqual(try contents(log.url), """
        time,mood
        2023-11-14T22:13:20Z,-2
        2023-11-14T22:14:20Z,4

        """)
    }

    func testOutOfRangeValuesAreRejected() throws {
        try log.append(MoodEntry(time: Date(), value: 6))
        try log.append(MoodEntry(time: Date(), value: -6))
        XCTAssertNil(log.lastEntry())
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.url.path))
    }

    func testLastEntryRoundTrips() throws {
        XCTAssertNil(log.lastEntry())
        let entry = MoodEntry(time: Date(timeIntervalSince1970: 1_700_000_000), value: 0)
        try log.append(MoodEntry(time: Date(timeIntervalSince1970: 1_699_999_000), value: 5))
        try log.append(entry)
        XCTAssertEqual(log.lastEntry(), entry)
    }

    func testExportCopyOfEmptyLogIsHeaderOnly() throws {
        let destination = directory.appendingPathComponent("export.csv")
        try log.exportCopy(to: destination)
        XCTAssertEqual(try contents(destination), "time,mood\n")
    }
}

final class DataExportTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testFolderHoldsAllThreeCSVs() throws {
        let locations = LocationLog(url: directory.appendingPathComponent("loc.csv"))
        let moods = MoodLog(url: directory.appendingPathComponent("mood.csv"))
        try locations.append(LocationSample(time: Date(), latitude: 1, longitude: 2))
        try moods.append(MoodEntry(time: Date(), value: 3))
        let entry = TimeEntry(timerID: UUID(), timerName: "Work", startedAt: Date(), stoppedAt: Date().addingTimeInterval(120))

        let folder = try DataExport.writeFolder(
            at: directory.appendingPathComponent("Export"),
            entries: [entry], locations: locations, moods: moods
        )

        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(names, ["Timecard-Locations.csv", "Timecard-Moods.csv", "Timecard-Runs.csv"])
        let runs = try String(contentsOf: folder.appendingPathComponent("Timecard-Runs.csv"), encoding: .utf8)
        XCTAssertTrue(runs.hasPrefix(CSVExporter.header))
        XCTAssertTrue(runs.contains(",Work,"))
        let moodCSV = try String(contentsOf: folder.appendingPathComponent("Timecard-Moods.csv"), encoding: .utf8)
        XCTAssertTrue(moodCSV.hasSuffix(",3\n"))
    }

    func testEmptyLogsStillExportAsHeaders() throws {
        let folder = try DataExport.writeFolder(
            at: directory.appendingPathComponent("Export"),
            entries: [],
            locations: LocationLog(url: directory.appendingPathComponent("loc.csv")),
            moods: MoodLog(url: directory.appendingPathComponent("mood.csv"))
        )
        let locations = try String(contentsOf: folder.appendingPathComponent("Timecard-Locations.csv"), encoding: .utf8)
        XCTAssertEqual(locations, "time,longitude,latitude\n")
    }

    func testRewritingReplacesAnOldFolder() throws {
        let target = directory.appendingPathComponent("Export")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try "stale".write(to: target.appendingPathComponent("old.txt"), atomically: true, encoding: .utf8)
        try DataExport.writeFolder(
            at: target, entries: [],
            locations: LocationLog(url: directory.appendingPathComponent("loc.csv")),
            moods: MoodLog(url: directory.appendingPathComponent("mood.csv"))
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.appendingPathComponent("old.txt").path))
    }
}
