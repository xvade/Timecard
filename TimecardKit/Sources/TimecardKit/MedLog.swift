import Foundation

/// One dose taken: how much, and when.
public struct MedEntry: Equatable {
    public var time: Date
    public var doseMilligrams: Int

    public init(time: Date, doseMilligrams: Int) {
        self.time = time
        self.doseMilligrams = doseMilligrams
    }
}

/// The med log's CSV format. Columns:
///
/// | Column    | Example                     | Meaning                          |
/// |-----------|-----------------------------|----------------------------------|
/// | `time`    | `2026-06-05T09:00:00-07:00` | ISO 8601, local time with offset |
/// | `dose_mg` | `40`                        | The dose recorded, in milligrams |
public enum MedCSV {
    public static let header = "time,dose_mg"

    public static func row(for entry: MedEntry, dateFormatter: ISO8601DateFormatter = .timecardDefault) -> String {
        "\(dateFormatter.string(from: entry.time)),\(entry.doseMilligrams)"
    }

    /// Parses a row written by ``row(for:dateFormatter:)``; nil if malformed.
    public static func entry(fromRow row: String, dateFormatter: ISO8601DateFormatter = .timecardDefault) -> MedEntry? {
        let fields = row.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count == 2,
              let time = dateFormatter.date(from: String(fields[0])),
              let dose = Int(fields[1]), dose >= 0 else { return nil }
        return MedEntry(time: time, doseMilligrams: dose)
    }
}

/// On-disk med history (`Timecard-Meds.csv` in Documents), kept apart from
/// ``TimecardData`` like the mood and location logs.
///
/// Doses are appended as they are recorded. Unlike the mood, focus and
/// location logs, the most recent entry can be corrected — deleted, or given a
/// different time (see ``CorrectableLog``, shared with ``MiscLog``).
public final class MedLog {
    /// The doses offered, in milligrams.
    public static let doses = [0, 40, 50]

    private let log: CorrectableLog<MedEntry>

    public var url: URL { log.file.url }

    public init(url: URL, dateFormatter: ISO8601DateFormatter = .timecardDefault) {
        log = CorrectableLog(
            file: AppendOnlyCSVFile(url: url, header: MedCSV.header),
            row: { MedCSV.row(for: $0, dateFormatter: dateFormatter) },
            entry: { MedCSV.entry(fromRow: $0, dateFormatter: dateFormatter) },
            time: \.time
        )
    }

    public static func documentsLog(filename: String = "Timecard-Meds.csv") -> MedLog {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return MedLog(url: documents.appendingPathComponent(filename))
    }

    /// Records a dose. Doses outside ``doses`` are rejected. An entry timed
    /// before the latest one already recorded is filed in its place in time.
    public func append(_ entry: MedEntry) throws {
        guard Self.doses.contains(entry.doseMilligrams) else { return }
        try log.append(entry)
    }

    /// The most recent dose, if any.
    public func lastEntry() -> MedEntry? {
        log.lastEntry()
    }

    /// Deletes the most recent dose and returns it; nil (and no change) if
    /// there is none.
    @discardableResult
    public func removeLast() throws -> MedEntry? {
        try log.removeLast()
    }

    /// Changes when the most recent dose was taken and returns the entry as
    /// stored (times are kept to the second); nil if there is none. If the new
    /// time is before an earlier dose, the entry moves to its place in time —
    /// and so stops being the most recent.
    @discardableResult
    public func updateLast(time: Date) throws -> MedEntry? {
        try log.updateLast(time: time)
    }

    /// Copies the whole log to `destination` (replacing anything there); just
    /// the header if nothing has been recorded.
    @discardableResult
    public func exportCopy(to destination: URL) throws -> URL {
        try log.file.copy(to: destination)
    }
}
