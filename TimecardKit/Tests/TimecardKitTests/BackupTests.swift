import XCTest
@testable import TimecardKit

/// Records the calls made to a ``BackupWriter`` so tests can assert when (and
/// with what) the store triggers a backup.
private final class SpyBackupWriter: BackupWriter {
    private(set) var calls: [[TimeEntry]] = []
    func backup(entries: [TimeEntry]) { calls.append(entries) }
}

final class BackupTests: XCTestCase {
    private var clock: Date!
    private var spy: SpyBackupWriter!
    private var store: TimecardStore!
    private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() {
        super.setUp()
        clock = epoch
        spy = SpyBackupWriter()
        store = TimecardStore(
            storage: InMemoryTimecardStorage(),
            backupWriter: spy,
            now: { self.clock }
        )
    }

    @discardableResult
    private func advance(by seconds: TimeInterval) -> Date {
        clock = clock.addingTimeInterval(seconds)
        return clock
    }

    // MARK: Store triggers backup only when a run is recorded

    func testStartingFirstTimerDoesNotBackUpYet() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        XCTAssertTrue(spy.calls.isEmpty, "no run has completed, nothing to back up")
    }

    func testStoppingBacksUpWithRecordedRun() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 60)
        store.stopTimer()
        XCTAssertEqual(spy.calls.count, 1)
        XCTAssertEqual(spy.calls.last?.count, 1)
        XCTAssertEqual(spy.calls.last?.first?.duration, 60)
    }

    func testSwitchingTimersBacksUp() {
        let work = store.addTimer(name: "Work")
        let email = store.addTimer(name: "Email")
        store.startTimer(work.id)
        advance(by: 30)
        store.startTimer(email.id)        // records Work's run
        XCTAssertEqual(spy.calls.count, 1)
        XCTAssertEqual(spy.calls.last?.first?.timerName, "Work")
    }

    func testRestartingBacksUp() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 10)
        store.startTimer(work.id)         // restart records previous run
        XCTAssertEqual(spy.calls.count, 1)
    }

    func testRemovingRunningTimerBacksUp() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 10)
        store.removeTimer(work.id)
        XCTAssertEqual(spy.calls.count, 1)
    }

    func testEditingTimersDoesNotBackUp() {
        let work = store.addTimer(name: "Work")
        store.renameTimer(work.id, to: "Deep Work")
        store.moveTimers(fromOffsets: IndexSet(integer: 0), toOffset: 1)
        _ = store.addTimer(name: "Email")
        XCTAssertTrue(spy.calls.isEmpty, "edits don't change run history")
    }

    func testBackupNowSendsCurrentEntries() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 5)
        store.stopTimer()                 // 1 backup
        store.backupNow()                 // explicit backup -> 2
        XCTAssertEqual(spy.calls.count, 2)
        XCTAssertEqual(spy.calls.last?.count, 1)
    }
}

/// Tests for the concrete CSV file backup writer.
final class CSVFileBackupWriterTests: XCTestCase {
    private var url: URL!

    private let utc: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    override func setUp() {
        super.setUp()
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("backup-test-\(UUID().uuidString).csv")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
        super.tearDown()
    }

    private func sampleEntry() -> TimeEntry {
        TimeEntry(
            timerID: UUID(),
            timerName: "Work",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            stoppedAt: Date(timeIntervalSince1970: 1_700_000_060)
        )
    }

    func testWritesCSVForEntries() throws {
        let writer = CSVFileBackupWriter(url: url, dateFormatter: utc)
        writer.backup(entries: [sampleEntry()])
        let contents = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(contents.hasPrefix(CSVExporter.header))
        XCTAssertTrue(contents.contains("Work,"))
        XCTAssertTrue(contents.contains(",60\n"))
    }

    func testEmptyEntriesDoesNotCreateFile() {
        let writer = CSVFileBackupWriter(url: url, dateFormatter: utc)
        writer.backup(entries: [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path),
                       "an empty backup must not be written")
    }

    func testEmptyEntriesDoesNotClobberExistingBackup() throws {
        try "OLD GOOD BACKUP".write(to: url, atomically: true, encoding: .utf8)
        let writer = CSVFileBackupWriter(url: url, dateFormatter: utc)
        writer.backup(entries: [])
        let contents = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(contents, "OLD GOOD BACKUP", "existing backup preserved")
    }
}
