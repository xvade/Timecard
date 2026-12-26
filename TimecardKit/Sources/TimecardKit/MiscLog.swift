import Foundation

/// One press of the misc page's button: just when.
public struct MiscEntry: Equatable {
    public var time: Date

    public init(time: Date) {
        self.time = time
    }
}

/// The misc log's CSV format. One column:
///
/// | Column | Example                     | Meaning                          |
/// |--------|-----------------------------|----------------------------------|
/// | `time` | `2026-06-05T09:00:00-07:00` | ISO 8601, local time with offset |
public enum MiscCSV {
    public static let header = "time"

    public static func row(for entry: MiscEntry, dateFormatter: ISO8601DateFormatter = .timecardDefault) -> String {
        dateFormatter.string(from: entry.time)
    }

    /// Parses a row written by ``row(for:dateFormatter:)``; nil if malformed.
    public static func entry(fromRow row: String, dateFormatter: ISO8601DateFormatter = .timecardDefault) -> MiscEntry? {
        // One field only: the date parser would otherwise read the time off the
        // front of a row with more columns.
        guard !row.contains(","), let time = dateFormatter.date(from: row) else { return nil }
        return MiscEntry(time: time)
    }
}

/// On-disk misc history (`Timecard-Misc.csv` in Documents): the times the misc
/// page's one button was pressed. Kept apart from ``TimecardData`` like the
/// other logs, and correctable in the same ways as ``MedLog``: the most recent
/// entry can be deleted or given a different time.
public final class MiscLog {
    private let log: CorrectableLog<MiscEntry>

    public var url: URL { log.file.url }

    public init(url: URL, dateFormatter: ISO8601DateFormatter = .timecardDefault) {
        log = CorrectableLog(
            file: AppendOnlyCSVFile(url: url, header: MiscCSV.header),
            row: { MiscCSV.row(for: $0, dateFormatter: dateFormatter) },
            entry: { MiscCSV.entry(fromRow: $0, dateFormatter: dateFormatter) },
            time: \.time
        )
    }

    public static func documentsLog(filename: String = "Timecard-Misc.csv") -> MiscLog {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return MiscLog(url: documents.appendingPathComponent(filename))
    }

    /// Records a press. One timed before the latest already recorded is filed
    /// in its place in time.
    public func append(_ entry: MiscEntry) throws {
        try log.append(entry)
    }

    /// The most recent press, if any.
    public func lastEntry() -> MiscEntry? {
        log.lastEntry()
    }

    /// Deletes the most recent press and returns it; nil (and no change) if
    /// there is none.
    @discardableResult
    public func removeLast() throws -> MiscEntry? {
        try log.removeLast()
    }

    /// Changes the time of the most recent press and returns the entry as
    /// stored (times are kept to the second); nil if there is none. Moved
    /// before an earlier press, it stops being the most recent.
    @discardableResult
    public func updateLast(time: Date) throws -> MiscEntry? {
        try log.updateLast(time: time)
    }

    /// Copies the whole log to `destination` (replacing anything there); just
    /// the header if nothing has been recorded.
    @discardableResult
    public func exportCopy(to destination: URL) throws -> URL {
        try log.file.copy(to: destination)
    }
}
