import Foundation

/// The single "Export" bundle: one folder holding every CSV the app keeps —
/// completed runs, the location log, and the mood log. Each file is always
/// present (header-only when empty) so the folder's shape never varies.
public enum DataExport {
    public static let runsFilename = "Timecard-Runs.csv"
    public static let locationsFilename = "Timecard-Locations.csv"
    public static let moodsFilename = "Timecard-Moods.csv"

    /// Writes the three CSVs into `folder`, replacing the folder if it exists.
    @discardableResult
    public static func writeFolder(
        at folder: URL,
        entries: [TimeEntry],
        locations: LocationLog,
        moods: MoodLog,
        dateFormatter: ISO8601DateFormatter = .timecardDefault
    ) throws -> URL {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: folder.path) {
            try fileManager.removeItem(at: folder)
        }
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        try CSVExporter.write(
            entries: entries,
            to: folder.appendingPathComponent(runsFilename),
            dateFormatter: dateFormatter
        )
        try locations.exportCopy(to: folder.appendingPathComponent(locationsFilename))
        try moods.exportCopy(to: folder.appendingPathComponent(moodsFilename))
        return folder
    }
}
