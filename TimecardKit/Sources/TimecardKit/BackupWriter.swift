import Foundation

/// Performs an out-of-band backup of recorded runs.
///
/// Kept behind a protocol so the destination can change without touching the
/// store: today it's a CSV file in the app's Documents directory (visible in
/// the Files app and Finder); a future version could back up to iCloud, a
/// server, etc.
public protocol BackupWriter {
    /// Persists a backup of all completed runs. Implementations should be
    /// resilient — a failed backup must never disrupt the app.
    func backup(entries: [TimeEntry])
}

/// Writes the full run history as a CSV file to a fixed, user-accessible
/// location. Invoked automatically by ``TimecardStore`` whenever a run is
/// recorded, so the backup is always current without the user remembering to
/// export.
public final class CSVFileBackupWriter: BackupWriter {
    private let url: URL
    private let dateFormatter: ISO8601DateFormatter

    public init(url: URL, dateFormatter: ISO8601DateFormatter = .timecardDefault) {
        self.url = url
        self.dateFormatter = dateFormatter
    }

    /// Backup file in the app's Documents directory. When the app enables file
    /// sharing, this directory is browsable in the Files app (On My iPhone ›
    /// Timecard) and in Finder when the device is connected — so the backup can
    /// be copied off-device or dragged into iCloud Drive.
    public static func documentsBackup(filename: String = "Timecard-Backup.csv") -> CSVFileBackupWriter {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return CSVFileBackupWriter(url: documents.appendingPathComponent(filename))
    }

    public func backup(entries: [TimeEntry]) {
        // Never clobber a good backup with an empty file (e.g. before any run
        // exists, or some transient empty state). The backup only ever reflects
        // real recorded history.
        guard !entries.isEmpty else { return }
        // Best-effort: a backup failure must not interrupt tracking.
        try? CSVExporter.write(entries: entries, to: url, dateFormatter: dateFormatter)
    }
}
