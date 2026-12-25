import XCTest
@testable import TimecardKit

/// Records the snapshots passed to a ``BackupWriter`` so tests can assert what
/// the store backs up and when.
private final class SpyBackupWriter: BackupWriter {
    private(set) var calls: [TimecardData] = []
    /// When set, every backup fails with it (after being recorded).
    var error: Error?
    func backup(_ data: TimecardData) throws {
        calls.append(data)
        if let error { throw error }
    }
    var lastData: TimecardData? { calls.last }
}

private struct BackupFailure: Error {}

/// Verifies that the store backs up the full state on every change.
final class BackupTriggerTests: XCTestCase {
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

    func testEverySetupChangeIsBackedUp() {
        let work = store.addTimer(name: "Work")            // 1
        store.renameTimer(work.id, to: "Deep Work")        // 2
        store.setTopLevelColor("Deep Work", to: TimerColor(red: 1, green: 0, blue: 0)) // 3
        store.addTimer(name: "Email")                      // 4
        store.moveTimers(fromOffsets: IndexSet(integer: 0), toOffset: 2) // 5

        XCTAssertEqual(spy.calls.count, 5, "each edit refreshes the backup")
        // The latest snapshot reflects the rename, recolor, addition, and reorder.
        XCTAssertEqual(spy.lastData?.timers.map(\.name), ["Email", "Deep Work"])
        XCTAssertEqual(spy.lastData?.topLevelColors["Deep Work"], TimerColor(red: 1, green: 0, blue: 0))
    }

    func testColorIsIncludedInBackup() {
        let green = TimerColor(red: 0, green: 1, blue: 0)
        store.addTimer(name: "Work", color: green)
        XCTAssertEqual(spy.lastData?.topLevelColors["Work"], green)
    }

    func testRunsAreBackedUp() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        advance(by: 60)
        store.stopTimer()

        XCTAssertEqual(spy.lastData?.entries.count, 1)
        XCTAssertEqual(spy.lastData?.entries.first?.duration, 60)
        XCTAssertNil(spy.lastData?.activeRun)
    }

    func testActiveRunIsCapturedInBackup() {
        let work = store.addTimer(name: "Work")
        store.startTimer(work.id)
        XCTAssertEqual(spy.lastData?.activeRun?.timerID, work.id)
    }

    func testBackupNowSendsCurrentData() {
        let work = store.addTimer(name: "Work")
        let countAfterAdd = spy.calls.count
        XCTAssertTrue(store.backupNow(), "a written backup reports success")
        XCTAssertEqual(spy.calls.count, countAfterAdd + 1)
        XCTAssertEqual(spy.lastData?.timers.first?.id, work.id)
    }

    /// Editing history backs up once per edit (it used to back up twice).
    func testEachRunEditIsBackedUpExactlyOnce() {
        let work = store.addTimer(name: "Work")
        let other = store.addTimer(name: "Other")
        store.startTimer(work.id); advance(by: 600); store.stopTimer()
        advance(by: 600)
        store.startTimer(work.id); advance(by: 600); store.stopTimer()
        let first = store.entries[0]

        var before = spy.calls.count
        store.updateEntry(first.id, startedAt: first.startedAt, stoppedAt: first.stoppedAt.addingTimeInterval(60))
        XCTAssertEqual(spy.calls.count, before + 1, "updateEntry")

        before = spy.calls.count
        store.reassignEntry(first.id, toTimer: other.id)
        XCTAssertEqual(spy.calls.count, before + 1, "reassignEntry")

        before = spy.calls.count
        XCTAssertNotNil(store.createGapFillEntry(at: first.stoppedAt.addingTimeInterval(120), now: clock))
        XCTAssertEqual(spy.calls.count, before + 1, "createGapFillEntry")

        before = spy.calls.count
        store.deleteEntry(first.id)
        XCTAssertEqual(spy.calls.count, before + 1, "deleteEntry")
    }

    /// A backup that can't be written is reported, not swallowed, and the
    /// report clears once a backup succeeds again.
    func testFailedBackupIsRecordedAndClearsOnSuccess() {
        spy.error = BackupFailure()
        store.addTimer(name: "Work")
        XCTAssertTrue(store.lastBackupError is BackupFailure)
        XCTAssertFalse(store.backupNow(), "a failed manual backup reports failure")
        XCTAssertEqual(store.timers.map(\.name), ["Work"], "the change itself still took effect")

        spy.error = nil
        XCTAssertTrue(store.backupNow())
        XCTAssertNil(store.lastBackupError)
    }
}

/// CSV history backup writer.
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
            .appendingPathComponent("csv-backup-\(UUID().uuidString).csv")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
        super.tearDown()
    }

    private func dataWithOneEntry() -> TimecardData {
        let entry = TimeEntry(
            timerID: UUID(),
            timerName: "Work",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            stoppedAt: Date(timeIntervalSince1970: 1_700_000_060)
        )
        return TimecardData(entries: [entry])
    }

    func testWritesCSVForEntries() throws {
        let writer = CSVFileBackupWriter(url: url, dateFormatter: utc)
        try writer.backup(dataWithOneEntry())
        let contents = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(contents.hasPrefix(CSVExporter.header))
        XCTAssertTrue(contents.contains(",60\n"))
    }

    func testNoEntriesWritesNoFile() throws {
        let writer = CSVFileBackupWriter(url: url, dateFormatter: utc)
        // Timers but no completed runs -> CSV (history only) writes nothing.
        try writer.backup(TimecardData(timers: [TimerDefinition(name: "Work")]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testEmptyDoesNotClobberExistingFile() throws {
        try "OLD".write(to: url, atomically: true, encoding: .utf8)
        try CSVFileBackupWriter(url: url, dateFormatter: utc).backup(TimecardData())
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "OLD")
    }
}

/// Full-state JSON backup writer.
final class JSONFileBackupWriterTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        super.setUp()
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("json-backup-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
        super.tearDown()
    }

    func testWritesFullStateThatRoundTrips() throws {
        let work = TimerDefinition(name: "Work")
        let email = TimerDefinition(name: "Email")
        let entry = TimeEntry(
            timerID: email.id, timerName: "Email",
            startedAt: Date(timeIntervalSince1970: 10),
            stoppedAt: Date(timeIntervalSince1970: 70)
        )
        let data = TimecardData(
            timers: [work, email],   // order matters
            entries: [entry],
            activeRun: ActiveRun(timerID: work.id, timerName: "Work", startedAt: Date(timeIntervalSince1970: 100)),
            // Colors belong to top-level groups (here, the two root timers).
            topLevelColors: [
                "Work": TimerColor(red: 0, green: 0.5, blue: 1),
                "Email": TimerColor(red: 0.2, green: 0.8, blue: 0.3),
            ]
        )

        try JSONFileBackupWriter(url: url).backup(data)

        let restored = try JSONDecoder().decode(TimecardData.self, from: Data(contentsOf: url))
        XCTAssertEqual(restored, data, "the JSON snapshot restores names, colors, order, history, and active run")
    }

    func testWritesEvenWithTimersButNoRunsYet() throws {
        let data = TimecardData(timers: [TimerDefinition(name: "Work", color: TimerColor(red: 1, green: 0, blue: 0))])
        try JSONFileBackupWriter(url: url).backup(data)
        let restored = try JSONDecoder().decode(TimecardData.self, from: Data(contentsOf: url))
        // A color still held by the timer itself (as before colors belonged to
        // groups) is written, and read back, as its group's color.
        XCTAssertEqual(restored.topLevelColors["Work"], TimerColor(red: 1, green: 0, blue: 0))
    }

    func testSkipsWhenCompletelyEmpty() throws {
        try JSONFileBackupWriter(url: url).backup(TimecardData())
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testEmptyDoesNotClobberExistingSnapshot() throws {
        try "OLD".write(to: url, atomically: true, encoding: .utf8)
        try JSONFileBackupWriter(url: url).backup(TimecardData())
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "OLD")
    }
}

/// Composite writer fans out to every wrapped writer.
final class CompositeBackupWriterTests: XCTestCase {
    func testFansOutToAllWriters() throws {
        let a = SpyBackupWriter()
        let b = SpyBackupWriter()
        let composite = CompositeBackupWriter([a, b])
        try composite.backup(TimecardData(timers: [TimerDefinition(name: "Work")]))
        XCTAssertEqual(a.calls.count, 1)
        XCTAssertEqual(b.calls.count, 1)
    }

    /// One writer failing doesn't stop the others, and the failure is reported.
    func testAFailingWriterDoesNotStopTheOthers() {
        let failing = SpyBackupWriter()
        failing.error = BackupFailure()
        let healthy = SpyBackupWriter()
        let composite = CompositeBackupWriter([failing, healthy])
        XCTAssertThrowsError(try composite.backup(TimecardData(timers: [TimerDefinition(name: "Work")]))) {
            XCTAssertTrue($0 is BackupFailure)
        }
        XCTAssertEqual(healthy.calls.count, 1, "the writer after the failing one still ran")
    }
}

/// Dated daily copies written alongside the JSON mirror.
final class DailySnapshotTests: XCTestCase {
    private var root: URL!
    private var mirror: URL { root.appendingPathComponent("Timecard-Backup.json") }
    private var snapshots: URL { root.appendingPathComponent("Backups", isDirectory: true) }
    private var clock = Date()
    private var utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// 2026-06-05 12:00:00 UTC.
    private let noonJune5 = Date(timeIntervalSince1970: 1_780_660_800)
    private let day: TimeInterval = 86_400

    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("snapshots-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        clock = noonJune5
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    private func writer(keep: Int = 30) -> JSONFileBackupWriter {
        JSONFileBackupWriter(
            url: mirror, snapshotDirectory: snapshots, snapshotsToKeep: keep,
            calendar: utc, now: { self.clock }
        )
    }

    private func data(named name: String) -> TimecardData {
        TimecardData(timers: [TimerDefinition(name: name)])
    }

    private func snapshotNames() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: snapshots.path).sorted()
    }

    private func timerNames(inSnapshot name: String) throws -> [String] {
        let raw = try Data(contentsOf: snapshots.appendingPathComponent(name))
        return try JSONDecoder().decode(TimecardData.self, from: raw).timers.map(\.name)
    }

    func testWritesADatedCopyNamedForTheDay() throws {
        try writer().backup(data(named: "Work"))
        XCTAssertEqual(try snapshotNames(), ["Timecard-2026-06-05.json"])
        XCTAssertEqual(try timerNames(inSnapshot: "Timecard-2026-06-05.json"), ["Work"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: mirror.path), "the mirror is still written")
    }

    /// Today's copy follows the latest state; a past day's copy is frozen at
    /// that day's final state — which is what makes yesterday recoverable.
    func testTodayIsRewrittenAndEarlierDaysAreLeftAlone() throws {
        let json = writer()
        try json.backup(data(named: "Morning"))
        clock = noonJune5.addingTimeInterval(3_600)
        try json.backup(data(named: "Evening"))
        XCTAssertEqual(try snapshotNames(), ["Timecard-2026-06-05.json"], "still one copy for the day")
        XCTAssertEqual(try timerNames(inSnapshot: "Timecard-2026-06-05.json"), ["Evening"])

        clock = noonJune5.addingTimeInterval(day)
        try json.backup(data(named: "Next day"))
        XCTAssertEqual(try snapshotNames(), ["Timecard-2026-06-05.json", "Timecard-2026-06-06.json"])
        XCTAssertEqual(try timerNames(inSnapshot: "Timecard-2026-06-05.json"), ["Evening"],
                       "yesterday's copy keeps yesterday's final state")
        XCTAssertEqual(try timerNames(inSnapshot: "Timecard-2026-06-06.json"), ["Next day"])
    }

    func testKeepsOnlyTheNewestCopiesAndLeavesOtherFilesAlone() throws {
        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)
        let mine = snapshots.appendingPathComponent("Timecard-keep-me.json")
        try "MINE".write(to: mine, atomically: true, encoding: .utf8)

        let json = writer(keep: 3)
        for offset in 0..<5 {
            clock = noonJune5.addingTimeInterval(Double(offset) * day)
            try json.backup(data(named: "Day \(offset)"))
        }
        XCTAssertEqual(try snapshotNames(), [
            "Timecard-2026-06-07.json", "Timecard-2026-06-08.json", "Timecard-2026-06-09.json",
            "Timecard-keep-me.json",
        ], "the three newest dated copies remain, plus the file that isn't a dated copy")
        XCTAssertEqual(try String(contentsOf: mine, encoding: .utf8), "MINE")
    }

    func testAnEmptyDocumentWritesNoCopy() throws {
        try writer().backup(TimecardData())
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshots.path))
    }

    func testAnUnwritableSnapshotFolderIsReported() throws {
        // A plain file where the folder should be: the copy can't be written.
        try "in the way".write(to: snapshots, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try writer().backup(data(named: "Work")))
    }
}
