import Foundation

/// Performs an out-of-band backup of the app's state.
///
/// Kept behind a protocol so the destination/format can change without touching
/// the store. The app currently fans out (see ``CompositeBackupWriter``) to two
/// files in the Documents directory — a CSV of run history and a full-state JSON
/// snapshot — both visible in the Files app and Finder. A future version could
/// add an iCloud or server backend the same way.
public protocol BackupWriter {
    /// Persists a backup of the app's full state — timers (names, colors,
    /// order), run history, and the active run. Implementations decide what to
    /// keep, and must be resilient: a failed backup must never disrupt the app.
    func backup(_ data: TimecardData)
}

// MARK: - CSV history backup

/// Writes the run history as a CSV file (one row per completed run) to a fixed,
/// user-accessible location. This is the spreadsheet-friendly view of the data;
/// it intentionally does not include timer colors or ordering (see
/// ``JSONFileBackupWriter`` for a full, restorable snapshot).
public final class CSVFileBackupWriter: BackupWriter {
    private let url: URL
    private let dateFormatter: ISO8601DateFormatter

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

    public func backup(_ data: TimecardData) {
        // Never clobber a good backup with an empty file (e.g. before any run
        // exists). The CSV only ever reflects real recorded history.
        guard !data.entries.isEmpty else { return }
        // Best-effort: a backup failure must not interrupt tracking.
        try? CSVExporter.write(entries: data.entries, to: url, dateFormatter: dateFormatter)
    }
}

// MARK: - Full-state JSON backup

/// Writes a point-in-time snapshot of the **complete** app state as JSON —
/// timers with their names, colors, and order, the full run history, and the
/// active run. This is the restorable backup: dropping this file back in as
/// `timecard.json` recreates the exact setup, so colors and ordering survive
/// even deleting and reinstalling the app.
public final class JSONFileBackupWriter: BackupWriter {
    private let url: URL
    private let encoder: JSONEncoder

    public init(url: URL) {
        self.url = url
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    }

    public static func documentsBackup(filename: String = "Timecard-Backup.json") -> JSONFileBackupWriter {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return JSONFileBackupWriter(url: documents.appendingPathComponent(filename))
    }

    public func backup(_ data: TimecardData) {
        // Don't overwrite a good snapshot with an empty one. Note we write as
        // soon as there are any timers — the setup is worth backing up even
        // before the first run is recorded.
        guard !(data.timers.isEmpty && data.entries.isEmpty) else { return }
        do {
            let encoded = try encoder.encode(data)
            try encoded.write(to: url, options: .atomic)
        } catch {
            // Best-effort; in-memory state remains valid.
        }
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

    public func backup(_ data: TimecardData) {
        for writer in writers {
            writer.backup(data)
        }
    }
}
