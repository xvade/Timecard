import XCTest
@testable import TimecardKit

/// Copies kept before data is replaced, the CSV backup following a deleted
/// last run, and finding the newest backup.
final class BackupSafetyTests: XCTestCase {
    private var directory: URL!
    private var dataURL: URL { directory.appendingPathComponent("timecard.json") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("backup-safety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func files() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    private func entry(_ name: String = "Work", at seconds: TimeInterval = 0) -> TimeEntry {
        TimeEntry(timerID: UUID(), timerName: name,
                  startedAt: Date(timeIntervalSince1970: 1_700_000_000 + seconds),
                  stoppedAt: Date(timeIntervalSince1970: 1_700_000_060 + seconds))
    }

    // MARK: Restore keeps what it replaces

    func testRestoreKeepsACopyOfWhatItReplaces() throws {
        let store = TimecardStore(storage: FileTimecardStorage(url: dataURL))
        store.addTimer(name: "Mine")
        let before = try Data(contentsOf: dataURL)

        store.restore(TimecardData(timers: [TimerDefinition(name: "From backup")]))
        XCTAssertEqual(store.timers.map(\.name), ["From backup"])
        let copy = try XCTUnwrap(try files().first { $0.hasPrefix("timecard-before-restore-") })
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(copy)), before)
        XCTAssertNil(store.lastBackupError)

        // The copy is itself a backup that can be restored.
        let undone = try TimecardData.decodeBackup(from: Data(contentsOf: directory.appendingPathComponent(copy)))
        XCTAssertEqual(undone.timers.map(\.name), ["Mine"])
    }

    func testRestoreIntoAnEmptyOrUnreadableStoreKeepsNoSuchCopy() {
        let empty = InMemoryTimecardStorage()
        TimecardStore(storage: empty).restore(TimecardData(timers: [TimerDefinition(name: "A")]))
        XCTAssertEqual(empty.keptCopies, [], "there was nothing to keep")

        let unreadable = InMemoryTimecardStorage(initial: TimecardData(timers: [TimerDefinition(name: "B")]))
        unreadable.loadError = CocoaError(.fileReadCorruptFile)
        TimecardStore(storage: unreadable).restore(TimecardData(timers: [TimerDefinition(name: "A")]))
        XCTAssertEqual(unreadable.keptCopies, [], "unreadable data is set aside instead")
        XCTAssertEqual(unreadable.setAsideCount, 1)
    }

    func testRestoreOverDataKeepsOneCopy() {
        let storage = InMemoryTimecardStorage(initial: TimecardData(timers: [TimerDefinition(name: "B")]))
        TimecardStore(storage: storage).restore(TimecardData(timers: [TimerDefinition(name: "A")]))
        XCTAssertEqual(storage.keptCopies, ["before-restore"])
    }

    // MARK: A file replaced behind the app

    func testAFileReplacedBehindTheStorageIsKeptBeforeTheNextSave() throws {
        let storage = FileTimecardStorage(url: dataURL)
        try storage.save(TimecardData(timers: [TimerDefinition(name: "Mine")]))
        _ = try storage.load()
        XCTAssertEqual(try files(), ["timecard.json"])

        // Someone copies another file over it (longer, so its size differs too).
        let foreign = try TimecardData(timers: (1...5).map { TimerDefinition(name: "Copied in \($0)") }).encodedJSON()
        try foreign.write(to: dataURL)

        try storage.save(TimecardData(timers: [TimerDefinition(name: "Mine"), TimerDefinition(name: "More")]))
        let kept = try XCTUnwrap(try files().first { $0.hasPrefix("timecard-replaced-") })
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(kept)), foreign)
        XCTAssertEqual(try storage.load().timers.map(\.name), ["Mine", "More"])

        // Its own saves are not "replaced".
        try storage.save(TimecardData(timers: [TimerDefinition(name: "Again")]))
        try storage.save(TimecardData(timers: [TimerDefinition(name: "And again")]))
        XCTAssertEqual(try files().count, 2)
    }

    func testAFileThatAppearsWhereThereWasNoneIsKeptToo() throws {
        let storage = FileTimecardStorage(url: dataURL)
        XCTAssertTrue(try storage.load().isEmpty)       // nothing there
        let foreign = try TimecardData(timers: [TimerDefinition(name: "Copied in")]).encodedJSON()
        try foreign.write(to: dataURL)
        try storage.save(TimecardData(timers: [TimerDefinition(name: "Typed into the empty app")]))
        let kept = try XCTUnwrap(try files().first { $0.hasPrefix("timecard-replaced-") })
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(kept)), foreign)
    }

    func testAFileThatWasOnlyTouchedIsNotAReplacement() throws {
        let storage = FileTimecardStorage(url: dataURL)
        try storage.save(TimecardData(timers: [TimerDefinition(name: "Mine")]))
        // Same bytes, another date (a sync tool, a backup, the Files app).
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 3600)], ofItemAtPath: dataURL.path)
        try storage.save(TimecardData(timers: [TimerDefinition(name: "Mine"), TimerDefinition(name: "More")]))
        XCTAssertEqual(try files(), ["timecard.json"])
    }

    func testOrdinaryUseKeepsNoCopies() throws {
        let store = TimecardStore(storage: FileTimecardStorage(url: dataURL))
        store.addTimer(name: "A")
        store.addTimer(name: "B")
        XCTAssertTrue(store.reload())
        store.addTimer(name: "C")
        XCTAssertEqual(try files(), ["timecard.json"])
        // A second store on the same file (a relaunch) is not a replacement either.
        let relaunched = TimecardStore(storage: FileTimecardStorage(url: dataURL))
        relaunched.addTimer(name: "D")
        XCTAssertEqual(try files(), ["timecard.json"])
    }

    // MARK: CSV backup

    func testDeletingTheLastRunEmptiesTheCSVBackup() throws {
        let url = directory.appendingPathComponent("Backup.csv")
        let writer = CSVFileBackupWriter(url: url)
        try writer.backup(TimecardData(entries: [entry()]))
        XCTAssertGreaterThan(try String(contentsOf: url, encoding: .utf8).split(separator: "\n").count, 1)

        try writer.backup(TimecardData())
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), CSVExporter.header + "\n",
                       "the run deleted in the app is gone from the backup too")
    }

    func testAnUnchangedHistoryIsNotRewritten() throws {
        let url = directory.appendingPathComponent("Backup.csv")
        let writer = CSVFileBackupWriter(url: url)
        let runs = [entry(), entry("Lunch", at: 600)]
        try writer.backup(TimecardData(entries: runs))
        try "MARK".write(to: url, atomically: true, encoding: .utf8)     // stands in for "untouched"

        try writer.backup(TimecardData(timers: [TimerDefinition(name: "Renamed")], entries: runs))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "MARK", "same runs: nothing to write")

        try writer.backup(TimecardData(entries: runs + [entry("Work", at: 1200)]))
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).hasPrefix(CSVExporter.header))

        // A file removed behind the writer is written again even if the runs are the same.
        try FileManager.default.removeItem(at: url)
        try writer.backup(TimecardData(entries: runs + [entry("Work", at: 1200)]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: Keeping the mirror

    func testTheMirrorIsKeptOncePerState() throws {
        let mirror = directory.appendingPathComponent("Timecard-Backup.json")
        let writer = JSONFileBackupWriter(url: mirror)
        XCTAssertNil(try writer.keepCopyOfMirror(), "no mirror, nothing to keep")

        try Data("{}".utf8).write(to: mirror)
        XCTAssertNil(try writer.keepCopyOfMirror(), "an empty mirror is not worth keeping")

        try writer.backup(TimecardData(timers: [TimerDefinition(name: "Everything")]))
        let copy = try XCTUnwrap(try writer.keepCopyOfMirror())
        XCTAssertTrue(copy.lastPathComponent.hasPrefix("Timecard-Backup-kept-"))
        XCTAssertEqual(try Data(contentsOf: copy), try Data(contentsOf: mirror))
        XCTAssertEqual(try writer.keepCopyOfMirror(), copy, "the same mirror again: the same copy")
        XCTAssertEqual(try files().count, 2)

        // The app, started empty, now writes over the mirror; the copy stays.
        try writer.backup(TimecardData(timers: [TimerDefinition(name: "Added to the empty app")]))
        XCTAssertEqual(try TimecardData.decodeBackup(from: Data(contentsOf: copy)).timers.map(\.name), ["Everything"])
    }

    // MARK: Newest backup

    func testNewestBackupIsTheMirrorElseTheLatestDatedCopy() throws {
        let mirror = directory.appendingPathComponent("Timecard-Backup.json")
        let snapshots = directory.appendingPathComponent("Backups", isDirectory: true)
        let writer = JSONFileBackupWriter(url: mirror, snapshotDirectory: snapshots)
        XCTAssertNil(writer.newestBackup(), "nothing backed up yet")

        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)
        try TimecardData(timers: [TimerDefinition(name: "Older")]).encodedJSON()
            .write(to: snapshots.appendingPathComponent("Timecard-2026-06-01.json"))
        try TimecardData(timers: [TimerDefinition(name: "Newer")]).encodedJSON()
            .write(to: snapshots.appendingPathComponent("Timecard-2026-06-02.json"))
        try "not a backup".write(to: snapshots.appendingPathComponent("notes.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(writer.newestBackup()?.data.timers.map(\.name), ["Newer"], "no mirror: the latest dated copy")

        try Data("{}".utf8).write(to: mirror)
        XCTAssertEqual(writer.newestBackup()?.data.timers.map(\.name), ["Newer"], "an empty mirror is passed over")

        try writer.backup(TimecardData(timers: [TimerDefinition(name: "Current")]))
        let newest = try XCTUnwrap(writer.newestBackup())
        XCTAssertEqual(newest.data.timers.map(\.name), ["Current"])
        XCTAssertNotNil(newest.savedAt)
    }
}
