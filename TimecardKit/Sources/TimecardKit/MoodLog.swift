import Foundation

/// One mood rating: the button pressed (-5…5) and when.
public struct MoodEntry: Equatable {
    public var time: Date
    public var value: Int

    public init(time: Date, value: Int) {
        self.time = time
        self.value = value
    }
}

/// The mood log's CSV format. Columns:
///
/// | Column | Example                     | Meaning                          |
/// |--------|-----------------------------|----------------------------------|
/// | `time` | `2026-06-05T09:00:00-07:00` | ISO 8601, local time with offset |
/// | `mood` | `-2`                        | The button pressed, -5 through 5 |
public enum MoodCSV {
    public static let header = "time,mood"

    public static func row(for entry: MoodEntry, dateFormatter: ISO8601DateFormatter = .timecardDefault) -> String {
        "\(dateFormatter.string(from: entry.time)),\(entry.value)"
    }

    /// Parses a row written by ``row(for:dateFormatter:)``; nil if malformed.
    public static func entry(fromRow row: String, dateFormatter: ISO8601DateFormatter = .timecardDefault) -> MoodEntry? {
        let fields = row.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count == 2,
              let time = dateFormatter.date(from: String(fields[0])),
              let value = Int(fields[1]) else { return nil }
        return MoodEntry(time: time, value: value)
    }
}

/// Append-only, on-disk mood history (`Timecard-Moods.csv` in Documents), kept
/// apart from ``TimecardData`` like the location log.
public final class MoodLog {
    /// The ratings offered, lowest to highest.
    public static let values = Array(-5...5)

    private let file: AppendOnlyCSVFile
    private let dateFormatter: ISO8601DateFormatter

    public var url: URL { file.url }

    public init(url: URL, dateFormatter: ISO8601DateFormatter = .timecardDefault) {
        file = AppendOnlyCSVFile(url: url, header: MoodCSV.header)
        self.dateFormatter = dateFormatter
    }

    public static func documentsLog(filename: String = "Timecard-Moods.csv") -> MoodLog {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return MoodLog(url: documents.appendingPathComponent(filename))
    }

    /// Records a rating. Values outside ``values`` are rejected.
    public func append(_ entry: MoodEntry) throws {
        guard Self.values.contains(entry.value) else { return }
        try file.append(MoodCSV.row(for: entry, dateFormatter: dateFormatter))
    }

    /// The most recent rating, if any.
    public func lastEntry() -> MoodEntry? {
        guard let row = try? file.rows().last else { return nil }
        return MoodCSV.entry(fromRow: row, dateFormatter: dateFormatter)
    }

    /// Copies the whole log to `destination` (replacing anything there); just
    /// the header if nothing has been recorded.
    @discardableResult
    public func exportCopy(to destination: URL) throws -> URL {
        try file.copy(to: destination)
    }
}
