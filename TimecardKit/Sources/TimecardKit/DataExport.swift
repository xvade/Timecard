import Foundation

/// The single "Export" bundle: one folder holding every CSV the app keeps —
/// completed runs, the location log, the mood log, and (when given) the focus,
/// med and misc logs. Each file is always present (header-only when empty) so the
/// folder's shape never varies.
public enum DataExport {
    public static let runsFilename = "Timecard-Runs.csv"
    public static let locationsFilename = "Timecard-Locations.csv"
    public static let moodsFilename = "Timecard-Moods.csv"
    public static let focusFilename = "Timecard-Focus.csv"
    public static let medsFilename = "Timecard-Meds.csv"
    public static let miscFilename = "Timecard-Misc.csv"

    /// Writes the CSVs into `folder`, replacing the folder if it exists.
    @discardableResult
    public static func writeFolder(
        at folder: URL,
        entries: [TimeEntry],
        locations: LocationLog,
        moods: MoodLog,
        focus: FocusLog? = nil,
        meds: MedLog? = nil,
        misc: MiscLog? = nil,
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
        try focus?.exportCopy(to: folder.appendingPathComponent(focusFilename))
        try meds?.exportCopy(to: folder.appendingPathComponent(medsFilename))
        try misc?.exportCopy(to: folder.appendingPathComponent(miscFilename))
        return folder
    }
}
