import Foundation

/// Performs an out-of-band backup of the app's state.
///
/// Kept behind a protocol so the destination/format can change without touching
/// the store. The app currently fans out (see ``CompositeBackupWriter``) to a
/// CSV of run history and a full-state JSON snapshot (with dated daily copies)
/// in the Documents directory, all visible in the Files app and Finder. A
/// future version could add an iCloud or server backend the same way.
public protocol BackupWriter {
    /// Persists a backup of the app's full state — timers (names, colors,
    /// order), run history, and the active run. Implementations decide what to
    /// keep. Throws when the backup could not be written; the store records
    /// that (``TimecardStore/lastBackupError``) and carries on, so a failed
    /// backup never disrupts tracking.
    func backup(_ data: TimecardData) throws
}

// MARK: - CSV history backup

/// Writes the run history as a CSV file (one row per completed run) to a fixed,
/// user-accessible location. This is the spreadsheet-friendly view of the data;
/// it intentionally does not include timer colors or ordering (see
/// ``JSONFileBackupWriter`` for a full, restorable snapshot).
public final class CSVFileBackupWriter: BackupWriter {
    private let url: URL
    private let dateFormatter: ISO8601DateFormatter
    /// The runs this writer last wrote, to skip rewriting an unchanged history
    /// (most changes — a rename, a color, a reorder — don't touch the runs) and
    /// to know that an emptied history was emptied here.
    private var lastWritten: [TimeEntry]?

    public init(url: URL, dateFormatter: ISO8601DateFormatter = .timecardDefault) {
        self.url = url
        self.dateFormatter = dateFormatter
    }

    /// Backup file in the app's Documents directory (browsable in Files/Finder
    /// when the app enables file sharing).
    public static func documentsBackup(filename: String = "Timecard-Backup.csv") -> CSVFileBackupWriter {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return CSVFileBackupWriter(url: documents.appendingPathComponent(filename))
    }

    public func backup(_ data: TimecardData) throws {
        // Never clobber a good backup with an empty file (e.g. before any run
        // exists, or after starting empty beside an older backup). The one
        // exception: this writer wrote the history itself and has now seen its
        // last run deleted, so the file is brought down to its header too.
        if data.entries.isEmpty, (lastWritten ?? []).isEmpty { return }
        if data.entries == lastWritten, FileManager.default.fileExists(atPath: url.path) { return }
        try CSVExporter.write(entries: data.entries, to: url, dateFormatter: dateFormatter)
        lastWritten = data.entries
    }
}

// MARK: - Full-state JSON backup

/// Writes a snapshot of the **complete** app state as JSON — timers with their
/// names, colors, and order, the full run history, and the active run. This is
/// the restorable backup: the app's "Restore from Backup…" reads it back.
///
/// Two things are written from the one encoded snapshot:
/// - the *mirror* at `url`, overwritten on every change, so it always matches
///   the latest state; and
/// - when `snapshotDirectory` is set, a *dated copy* named
///   `Timecard-yyyy-MM-dd.json` for the current day. Today's copy is rewritten
///   on every change; earlier days' copies are left alone, so each ends up
///   holding that day's final state. Only the newest `snapshotsToKeep` are kept.
///
/// The mirror alone can't undo a mistake — a wrong delete or restore reaches it
/// at once — which is what the dated copies are for.
public final class JSONFileBackupWriter: BackupWriter {
    /// Dated copies are named `<prefix>yyyy-MM-dd.json`.
    public static let snapshotPrefix = "Timecard-"

    /// The mirror file.
    public let url: URL
    private let snapshotDirectory: URL?
    private let snapshotsToKeep: Int
    private let now: () -> Date
    private let dayFormatter: DateFormatter

    public init(
        url: URL,
        snapshotDirectory: URL? = nil,
        snapshotsToKeep: Int = 30,
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.url = url
        self.snapshotDirectory = snapshotDirectory
        self.snapshotsToKeep = max(1, snapshotsToKeep)
        self.now = now
        // Fixed-format local date, so the names sort chronologically.
        dayFormatter = DateFormatter()
        dayFormatter.calendar = Calendar(identifier: .gregorian)
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"
    }

    /// The mirror `Timecard-Backup.json` in the app's Documents directory, with
    /// dated daily copies in a `Backups` folder beside it.
    public static func documentsBackup(
        filename: String = "Timecard-Backup.json",
        snapshotFolder: String = "Backups"
    ) -> JSONFileBackupWriter {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return JSONFileBackupWriter(
            url: documents.appendingPathComponent(filename),
            snapshotDirectory: documents.appendingPathComponent(snapshotFolder, isDirectory: true)
        )
    }

    public func backup(_ data: TimecardData) throws {
        // Don't overwrite a good snapshot with an empty one. Note we write as
        // soon as there are any timers — the setup is worth backing up even
        // before the first run is recorded.
        guard !(data.timers.isEmpty && data.entries.isEmpty) else { return }
        let encoded = try data.encodedJSON()
        try encoded.write(to: url, options: .atomic)
        if let snapshotDirectory {
            try writeDailySnapshot(encoded, in: snapshotDirectory)
        }
    }

    /// Writes today's dated copy, and prunes old ones when a new day's copy
    /// was just created (the only time the count can grow).
    private func writeDailySnapshot(_ encoded: Data, in directory: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let today = directory.appendingPathComponent(snapshotName(for: now()))
        let isNewDay = !files.fileExists(atPath: today.path)
        try encoded.write(to: today, options: .atomic)
        if isNewDay {
            try pruneSnapshots(in: directory)
        }
    }

    /// The newest backup this writer's files hold that has something in it: the
    /// mirror, or failing that the most recent dated copy. Used to offer a
    /// restore when the app finds itself with no data at all.
    public func newestBackup() -> (data: TimecardData, savedAt: Date?)? {
        var candidates = [url]
        if let snapshotDirectory,
           let names = try? FileManager.default.contentsOfDirectory(atPath: snapshotDirectory.path) {
            candidates += names.filter(isSnapshotName).sorted(by: >)
                .map { snapshotDirectory.appendingPathComponent($0) }
        }
        for candidate in candidates {
            guard let raw = try? Data(contentsOf: candidate),
                  let backup = try? TimecardData.decodeBackup(from: raw) else { continue }
            let attributes = try? FileManager.default.attributesOfItem(atPath: candidate.path)
            return (backup, attributes?[.modificationDate] as? Date)
        }
        return nil
    }

    /// Copies the mirror, if it holds anything, to
    /// `<name>-kept-<yyyyMMdd-HHmmss>.json` beside it, dated by when the mirror
    /// was last written; returns the copy, or `nil` when there was nothing to
    /// keep. For an app that starts with no data while its backup has some: the
    /// first thing added would otherwise overwrite the mirror (and today's
    /// dated copy) with a nearly empty state. One copy per state of the mirror:
    /// calling this again for the same mirror does nothing more.
    @discardableResult
    public func keepCopyOfMirror() throws -> URL? {
        let files = FileManager.default
        guard let raw = try? Data(contentsOf: url),
              (try? TimecardData.decodeBackup(from: raw)) != nil else { return nil }
        let modified = (try? files.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date ?? now()
        let stamp = DateFormatter()
        stamp.calendar = Calendar(identifier: .gregorian)
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.timeZone = dayFormatter.timeZone
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let name = url.deletingPathExtension().lastPathComponent + "-kept-" + stamp.string(from: modified)
        let copy = url.deletingLastPathComponent().appendingPathComponent(name).appendingPathExtension(url.pathExtension)
        if !files.fileExists(atPath: copy.path) {
            try raw.write(to: copy, options: .atomic)
        }
        return copy
    }

    private func snapshotName(for date: Date) -> String {
        Self.snapshotPrefix + dayFormatter.string(from: date) + ".json"
    }

    /// Deletes all but the newest `snapshotsToKeep` dated copies. Only files
    /// matching the dated-copy name are considered, so anything else the user
    /// keeps in the folder is left alone.
    private func pruneSnapshots(in directory: URL) throws {
        let files = FileManager.default
        let snapshots = try files.contentsOfDirectory(atPath: directory.path)
            .filter(isSnapshotName)
            .sorted(by: >)          // names sort chronologically; newest first
        for name in snapshots.dropFirst(snapshotsToKeep) {
            try files.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private func isSnapshotName(_ name: String) -> Bool {
        guard name.hasPrefix(Self.snapshotPrefix), name.hasSuffix(".json") else { return false }
        let day = name.dropFirst(Self.snapshotPrefix.count).dropLast(".json".count)
        return dayFormatter.date(from: String(day)) != nil
    }
}

// MARK: - Composite

/// Fans a backup out to several writers (e.g. CSV history + full JSON snapshot),
/// so the store still deals with a single ``BackupWriter``.
public final class CompositeBackupWriter: BackupWriter {
    private let writers: [BackupWriter]

    public init(_ writers: [BackupWriter]) {
        self.writers = writers
    }

    /// Runs every writer even if an earlier one fails, then rethrows the first
    /// failure — one unwritable destination shouldn't cost the others.
    public func backup(_ data: TimecardData) throws {
        var firstError: Error?
        for writer in writers {
            do {
                try writer.backup(data)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
    }
}
