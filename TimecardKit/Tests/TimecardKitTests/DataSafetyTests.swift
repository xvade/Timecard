import Combine
import XCTest
@testable import TimecardKit

private struct Unreadable: Error {}
private struct DiskFull: Error {}

/// Storage whose "set aside" step fails, for the case where even moving the
/// unreadable data out of the way isn't possible.
private final class StuckStorage: TimecardStorage {
    private(set) var saveCount = 0
    func load() throws -> TimecardData { throw Unreadable() }
    func save(_ data: TimecardData) throws { saveCount += 1 }
    func setAsideStoredData() throws { throw Unreadable() }
}

private final class CountingBackupWriter: BackupWriter {
    private(set) var count = 0
    func backup(_ data: TimecardData) throws { count += 1 }
}

/// The rule these tests pin down: stored data the app failed to read is never
/// written over. A failed load used to be treated as "no data yet", and the
/// next save — at the latest the autosave on leaving the foreground — replaced
/// the real file (and soon the backups) with an empty document.
final class FailedLoadTests: XCTestCase {
    private var storage: InMemoryTimecardStorage!
    private var backups: CountingBackupWriter!
    /// Already has its group colors, so loading it triggers no migration save.
    private let saved = TimecardData(
        timers: [TimerDefinition(name: "Work"), TimerDefinition(name: "Email")],
        topLevelColors: ["Work": .presets[0], "Email": .presets[1]]
    )

    override func setUp() {
        super.setUp()
        storage = InMemoryTimecardStorage(initial: saved)
        storage.loadError = Unreadable()
        backups = CountingBackupWriter()
    }

    private func makeStore() -> TimecardStore {
        TimecardStore(storage: storage, backupWriter: backups)
    }

    func testFailedLoadLeavesTheStoreNotLoaded() {
        let store = makeStore()
        XCTAssertTrue(store.loadError is Unreadable)
        XCTAssertTrue(store.timers.isEmpty, "nothing is shown from a file that couldn't be read")
        XCTAssertNil(store.lastSaveError, "a load failure is not a save failure")
    }

    func testNothingIsSavedOrBackedUpWhileNotLoaded() {
        let store = makeStore()
        store.autosave()
        store.persist()
        store.addTimer(name: "Typed into the empty app")
        XCTAssertFalse(store.backupNow(), "a manual backup can't succeed either")

        XCTAssertEqual(storage.saveCount, 0)
        XCTAssertEqual(storage.stored, saved, "the stored data is untouched")
        XCTAssertEqual(backups.count, 0, "and the backups are not overwritten with the placeholder")
    }

    func testReloadPicksUpTheDataOnceItIsReadable() {
        let store = makeStore()
        XCTAssertFalse(store.reload(), "still unreadable")
        XCTAssertNotNil(store.loadError)

        storage.loadError = nil            // e.g. the device was unlocked
        XCTAssertTrue(store.reload())
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.timers.map(\.name), ["Work", "Email"])

        // From here on it behaves like any loaded store.
        store.addTimer(name: "Lunch")
        XCTAssertEqual(storage.stored.timers.map(\.name), ["Work", "Email", "Lunch"])
    }

    func testReloadDiscardsAnythingEnteredWhileNotLoaded() {
        let store = makeStore()
        store.addTimer(name: "Typed into the empty app")
        storage.loadError = nil
        store.reload()
        XCTAssertEqual(store.timers.map(\.name), ["Work", "Email"], "the real data wins")
    }

    func testReloadIsANoOpWhenLoaded() {
        storage.loadError = nil
        let store = makeStore()
        store.addTimer(name: "Lunch")
        storage.loadError = Unreadable()   // would fail if it were actually attempted
        XCTAssertTrue(store.reload())
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.timers.count, 3)
    }

    func testRestoreSetsTheUnreadableDataAsideThenSaves() {
        let store = makeStore()
        let backup = TimecardData(timers: [TimerDefinition(name: "From backup")])
        store.restore(backup)

        XCTAssertNil(store.loadError)
        XCTAssertEqual(storage.setAsideCount, 1, "the unreadable original is kept, not overwritten")
        XCTAssertEqual(storage.stored.timers.map(\.name), ["From backup"])
        XCTAssertEqual(storage.saveCount, 1)
    }

    func testStartEmptySetsTheUnreadableDataAsideAndLoadsEmpty() {
        let store = makeStore()
        store.startEmpty()
        XCTAssertNil(store.loadError)
        XCTAssertEqual(storage.setAsideCount, 1)
        XCTAssertTrue(storage.stored.isEmpty)

        store.addTimer(name: "Fresh")
        XCTAssertEqual(storage.stored.timers.map(\.name), ["Fresh"], "saving works again")
    }

    func testStartEmptyDoesNothingToALoadedStore() {
        storage.loadError = nil
        let store = makeStore()
        store.startEmpty()
        XCTAssertEqual(store.timers.count, 2)
        XCTAssertEqual(storage.setAsideCount, 0)
        XCTAssertEqual(storage.saveCount, 0)
    }

    func testRestoreOnALoadedStoreSavesOnceAndSetsNothingAside() {
        storage.loadError = nil
        let store = makeStore()
        store.restore(TimecardData(timers: [TimerDefinition(name: "From backup")]))
        XCTAssertEqual(storage.setAsideCount, 0)
        XCTAssertEqual(storage.saveCount, 1)
        XCTAssertEqual(backups.count, 1)
    }

    /// If the unreadable data can't even be moved aside, replacing it is
    /// refused: the store stays not loaded and nothing is written.
    func testReplacingIsRefusedWhenTheDataCannotBeSetAside() {
        let stuck = StuckStorage()
        let store = TimecardStore(storage: stuck)
        store.restore(TimecardData(timers: [TimerDefinition(name: "From backup")]))
        store.startEmpty()
        XCTAssertNotNil(store.loadError)
        XCTAssertTrue(store.timers.isEmpty)
        XCTAssertEqual(stuck.saveCount, 0)
    }
}

/// `reload()` on a store that is already loaded: the app calls it every time it
/// becomes active, to pick up what an App Intent may have written meanwhile.
final class ReloadTests: XCTestCase {
    private let work = TimerDefinition(name: "Work")
    private var saved: TimecardData {
        TimecardData(timers: [work], topLevelColors: ["Work": .presets[0]])
    }

    /// The whole sequence that used to empty the app: started in the background
    /// before the phone's first unlock (by a location update or a Shortcut), it
    /// can't read its file; the user unlocks and opens it; leaving the
    /// background triggers the autosave before the reload.
    func testLaunchBeforeFirstUnlockThenOpeningTheAppKeepsTheData() {
        let saved = self.saved
        let storage = InMemoryTimecardStorage(initial: saved)
        storage.loadError = Unreadable()
        let store = TimecardStore(storage: storage)

        storage.loadError = nil          // the phone is unlocked
        store.autosave()                 // background -> inactive
        XCTAssertEqual(storage.stored, saved, "the autosave must not write the placeholder")
        XCTAssertTrue(store.reload())    // inactive -> active
        XCTAssertEqual(store.timers, [work])
    }

    func testPicksUpDataWrittenBehindTheStore() throws {
        let storage = InMemoryTimecardStorage(initial: saved)
        let store = TimecardStore(storage: storage)
        var changed = saved
        changed.tree.insertLeaf(TimerNode(label: "Work2", kind: .leaf), inGroupAt: [])
        changed.topLevelColors["Work2"] = .presets[1]
        try storage.save(changed)

        XCTAssertTrue(store.reload())
        XCTAssertEqual(store.timers.map(\.name), ["Work", "Work2"])
    }

    func testAnUnchangedDocumentIsNotRepublished() {
        let store = TimecardStore(storage: InMemoryTimecardStorage(initial: saved))
        var publishes = 0
        let watching = store.objectWillChange.sink { publishes += 1 }
        store.reload()
        XCTAssertEqual(publishes, 0, "nothing changed, so no view needs to redraw")
        watching.cancel()
    }

    /// After a failed save, memory holds changes storage doesn't. Re-reading
    /// storage then would throw them away.
    func testDoesNotDiscardChangesThatCouldNotBeSaved() {
        let storage = InMemoryTimecardStorage(initial: saved)
        let store = TimecardStore(storage: storage)
        storage.saveError = DiskFull()
        store.addTimer(name: "Unsaved")
        XCTAssertNotNil(store.lastSaveError)

        XCTAssertTrue(store.reload())
        XCTAssertEqual(store.timers.map(\.name), ["Work", "Unsaved"])

        storage.saveError = nil
        store.persist()
        XCTAssertEqual(storage.stored.timers.map(\.name), ["Work", "Unsaved"])
    }
}

/// A save that fails is reported and retried, never silently dropped.
final class FailedSaveTests: XCTestCase {
    func testFailedSaveIsRecordedAndClearsOnTheNextSuccess() {
        let storage = InMemoryTimecardStorage()
        let store = TimecardStore(storage: storage)

        storage.saveError = DiskFull()
        store.addTimer(name: "Work")
        XCTAssertTrue(store.lastSaveError is DiskFull)
        XCTAssertEqual(store.timers.map(\.name), ["Work"], "the change is kept in memory")
        XCTAssertTrue(storage.stored.timers.isEmpty, "but is not on disk yet")

        storage.saveError = nil
        store.persist()                    // what the app's Retry does
        XCTAssertNil(store.lastSaveError)
        XCTAssertEqual(storage.stored.timers.map(\.name), ["Work"])
    }
}

/// ``FileTimecardStorage`` against real files.
final class FileTimecardStorageTests: XCTestCase {
    private var directory: URL!
    private var url: URL { directory.appendingPathComponent("timecard.json") }

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("storage-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    /// Built once: every part of the document, with fractional-second dates.
    private let sample: TimecardData = {
        let work = TimerDefinition(name: "Work/Focus", color: TimerColor(red: 0.1, green: 0.2, blue: 0.3))
        return TimecardData(
            timers: [work, TimerDefinition(name: "Lunch")],
            entries: [TimeEntry(timerID: work.id, timerName: work.name,
                                startedAt: Date(timeIntervalSince1970: 1_700_000_000.25),
                                stoppedAt: Date(timeIntervalSince1970: 1_700_003_600.75))],
            activeRun: ActiveRun(timerID: work.id, timerName: work.name,
                                 startedAt: Date(timeIntervalSince1970: 1_700_010_000.5)),
            topLevelColors: ["Work": TimerColor(red: 1, green: 0, blue: 0)]
        )
    }()

    func testSaveThenLoadRoundTripsExactly() throws {
        let storage = FileTimecardStorage(url: url)
        try storage.save(sample)
        XCTAssertEqual(try FileTimecardStorage(url: url).load(), sample)
    }

    func testMissingFileLoadsAsAnEmptyDocument() throws {
        XCTAssertTrue(try FileTimecardStorage(url: url).load().isEmpty)
    }

    /// The reported bug, end to end: a file that can't be decoded must survive
    /// the app launching, autosaving and being used.
    func testAnUndecodableFileIsNotOverwrittenByTheStore() throws {
        let damaged = Data(#"{"schemaVersion":1,"timers":[{"name":"Work"}],"entries":[]}"#.utf8)  // timer lacks id
        try damaged.write(to: url)

        let store = TimecardStore(storage: FileTimecardStorage(url: url))
        XCTAssertNotNil(store.loadError)
        store.autosave()
        store.addTimer(name: "Typed into the empty app")
        store.persist()

        XCTAssertEqual(try Data(contentsOf: url), damaged, "the file is byte-for-byte what it was")
    }

    func testAFileFromANewerVersionIsRefusedAndLeftAlone() throws {
        let newer = Data(#"{"schemaVersion":3,"forest":{"kind":"or"},"timers":[]}"#.utf8)
        try newer.write(to: url)

        let store = TimecardStore(storage: FileTimecardStorage(url: url))
        XCTAssertEqual(store.loadError as? TimecardDataError,
                       .newerSchema(found: 3, supported: TimecardData.currentSchemaVersion))
        store.autosave()
        XCTAssertEqual(try Data(contentsOf: url), newer)
    }

    func testSetAsideKeepsTheFileUnderAnotherNameSoSavingStartsAfresh() throws {
        let damaged = Data("not json".utf8)
        try damaged.write(to: url)
        let storage = FileTimecardStorage(url: url)

        try storage.setAsideStoredData()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(names.count, 1)
        let kept = try XCTUnwrap(names.first)
        XCTAssertTrue(kept.hasPrefix("timecard-unreadable-") && kept.hasSuffix(".json"), kept)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(kept)), damaged)

        try storage.save(sample)
        XCTAssertEqual(try storage.load(), sample)
    }

    func testSetAsideWithNoFileDoesNothing() throws {
        try FileTimecardStorage(url: url).setAsideStoredData()
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    /// Starting empty through the store keeps the damaged original on disk.
    func testStartEmptyKeepsTheDamagedFile() throws {
        try Data("not json".utf8).write(to: url)
        let store = TimecardStore(storage: FileTimecardStorage(url: url))
        store.startEmpty()
        store.addTimer(name: "Fresh")

        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(names.count, 2)
        XCTAssertTrue(names.contains("timecard.json"))
        XCTAssertTrue(names.contains { $0.hasPrefix("timecard-unreadable-") }, "\(names)")
        XCTAssertEqual(try FileTimecardStorage(url: url).load().timers.map(\.name), ["Fresh"])
    }
}

/// What "Restore from Backup…" accepts.
final class BackupDecodingTests: XCTestCase {
    func testAcceptsARealBackup() throws {
        let backup = TimecardData(timers: [TimerDefinition(name: "Work")])
        let raw = try JSONEncoder().encode(backup)
        XCTAssertEqual(try TimecardData.decodeBackup(from: raw), backup)
    }

    /// Tolerant decoding turns any JSON object into an empty document; that
    /// must not be offered as a backup to replace everything with.
    func testRejectsUnrelatedJSON() {
        XCTAssertThrowsError(try TimecardData.decodeBackup(from: Data(#"{"name":"left-pad"}"#.utf8))) {
            XCTAssertEqual($0 as? TimecardDataError, .emptyBackup)
        }
    }

    func testRejectsABackupFromANewerVersion() {
        let newer = Data(#"{"schemaVersion":99,"timers":[]}"#.utf8)
        XCTAssertThrowsError(try TimecardData.decodeBackup(from: newer)) {
            XCTAssertEqual($0 as? TimecardDataError,
                           .newerSchema(found: 99, supported: TimecardData.currentSchemaVersion))
        }
    }

    func testRejectsNonJSON() {
        XCTAssertThrowsError(try TimecardData.decodeBackup(from: Data("hello".utf8)))
    }
}

/// The JSON export is the complete state, and Restore reads it back.
final class JSONExportTests: XCTestCase {
    func testExportedJSONRestoresToTheSameState() throws {
        var clock = Date(timeIntervalSince1970: 1_700_000_000)
        let store = TimecardStore(storage: InMemoryTimecardStorage(), now: { clock })
        let focus = store.addTimer(name: "Work/Focus", color: TimerColor(red: 1, green: 0, blue: 0))
        let lunch = store.addTimer(name: "Lunch")
        store.startTimer(focus.id)
        clock = clock.addingTimeInterval(3_600.5)
        store.startTimer(lunch.id)          // records the Focus run; Lunch is now running

        let exported = try store.exportJSON()
        XCTAssertEqual(try TimecardData.decodeBackup(from: exported), store.data,
                       "timers, colors, order, runs and the running timer all survive")
    }

    /// Stable output: the same state always exports to the same bytes.
    func testExportIsDeterministic() throws {
        let data = TimecardData(
            timers: [TimerDefinition(name: "B"), TimerDefinition(name: "A")],
            topLevelColors: ["B": .presets[1], "A": .presets[2]]
        )
        XCTAssertEqual(try data.encodedJSON(), try data.encodedJSON())
    }
}
