import XCTest
@testable import TimecardKit

/// Records the snapshots passed to a ``BackupWriter`` so tests can assert what
/// the store backs up and when.
private final class SpyBackupWriter: BackupWriter {
    private(set) var calls: [TimecardData] = []
    func backup(_ data: TimecardData) { calls.append(data) }
    var lastData: TimecardData? { calls.last }
}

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
        store.backupNow()
        XCTAssertEqual(spy.calls.count, countAfterAdd + 1)
        XCTAssertEqual(spy.lastData?.timers.first?.id, work.id)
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
        writer.backup(dataWithOneEntry())
        let contents = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(contents.hasPrefix(CSVExporter.header))
        XCTAssertTrue(contents.contains(",60\n"))
    }

    func testNoEntriesWritesNoFile() {
        let writer = CSVFileBackupWriter(url: url, dateFormatter: utc)
        // Timers but no completed runs -> CSV (history only) writes nothing.
        writer.backup(TimecardData(timers: [TimerDefinition(name: "Work")]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testEmptyDoesNotClobberExistingFile() throws {
        try "OLD".write(to: url, atomically: true, encoding: .utf8)
        CSVFileBackupWriter(url: url, dateFormatter: utc).backup(TimecardData())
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
        let work = TimerDefinition(name: "Work", color: TimerColor(red: 0, green: 0.5, blue: 1))
        let email = TimerDefinition(name: "Email", color: TimerColor(red: 0.2, green: 0.8, blue: 0.3))
        let entry = TimeEntry(
            timerID: email.id, timerName: "Email",
            startedAt: Date(timeIntervalSince1970: 10),
            stoppedAt: Date(timeIntervalSince1970: 70)
        )
        let data = TimecardData(
            timers: [work, email],   // order matters
            entries: [entry],
            activeRun: ActiveRun(timerID: work.id, timerName: "Work", startedAt: Date(timeIntervalSince1970: 100))
        )

        JSONFileBackupWriter(url: url).backup(data)

        let restored = try JSONDecoder().decode(TimecardData.self, from: Data(contentsOf: url))
        XCTAssertEqual(restored, data, "the JSON snapshot restores names, colors, order, history, and active run")
    }

    func testWritesEvenWithTimersButNoRunsYet() throws {
        let data = TimecardData(timers: [TimerDefinition(name: "Work", color: TimerColor(red: 1, green: 0, blue: 0))])
        JSONFileBackupWriter(url: url).backup(data)
        let restored = try JSONDecoder().decode(TimecardData.self, from: Data(contentsOf: url))
        XCTAssertEqual(restored.timers.first?.color, TimerColor(red: 1, green: 0, blue: 0))
    }

    func testSkipsWhenCompletelyEmpty() {
        JSONFileBackupWriter(url: url).backup(TimecardData())
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testEmptyDoesNotClobberExistingSnapshot() throws {
        try "OLD".write(to: url, atomically: true, encoding: .utf8)
        JSONFileBackupWriter(url: url).backup(TimecardData())
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "OLD")
    }
}

/// Composite writer fans out to every wrapped writer.
final class CompositeBackupWriterTests: XCTestCase {
    func testFansOutToAllWriters() {
        let a = SpyBackupWriter()
        let b = SpyBackupWriter()
        let composite = CompositeBackupWriter([a, b])
        composite.backup(TimecardData(timers: [TimerDefinition(name: "Work")]))
        XCTAssertEqual(a.calls.count, 1)
        XCTAssertEqual(b.calls.count, 1)
    }
}
