import Foundation

/// One focus rating: the button pressed (-5…5) and when.
public struct FocusEntry: Equatable {
    public var time: Date
    public var value: Int

    public init(time: Date, value: Int) {
        self.time = time
        self.value = value
    }
}

/// The focus log's CSV format. Columns:
///
/// | Column  | Example                     | Meaning                          |
/// |---------|-----------------------------|----------------------------------|
/// | `time`  | `2026-06-05T09:00:00-07:00` | ISO 8601, local time with offset |
/// | `focus` | `3`                         | The button pressed, -5 through 5 |
public enum FocusCSV {
    public static let header = "time,focus"

    public static func row(for entry: FocusEntry, dateFormatter: ISO8601DateFormatter = .timecardDefault) -> String {
        "\(dateFormatter.string(from: entry.time)),\(entry.value)"
    }

    /// Parses a row written by ``row(for:dateFormatter:)``; nil if malformed.
    public static func entry(fromRow row: String, dateFormatter: ISO8601DateFormatter = .timecardDefault) -> FocusEntry? {
        let fields = row.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count == 2,
              let time = dateFormatter.date(from: String(fields[0])),
              let value = Int(fields[1]) else { return nil }
        return FocusEntry(time: time, value: value)
    }
}

/// Append-only, on-disk focus history (`Timecard-Focus.csv` in Documents): the
/// twin of ``MoodLog``, in a file of its own, and like it kept apart from
/// ``TimecardData``.
public final class FocusLog {
    /// The ratings offered, lowest to highest.
    public static let values = Array(-5...5)

    private let file: AppendOnlyCSVFile
    private let dateFormatter: ISO8601DateFormatter

    public var url: URL { file.url }

    public init(url: URL, dateFormatter: ISO8601DateFormatter = .timecardDefault) {
        file = AppendOnlyCSVFile(url: url, header: FocusCSV.header)
        self.dateFormatter = dateFormatter
    }

    public static func documentsLog(filename: String = "Timecard-Focus.csv") -> FocusLog {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return FocusLog(url: documents.appendingPathComponent(filename))
    }

    /// Records a rating. Values outside ``values`` are rejected.
    public func append(_ entry: FocusEntry) throws {
        guard Self.values.contains(entry.value) else { return }
        try file.append(FocusCSV.row(for: entry, dateFormatter: dateFormatter))
    }

    /// The most recent rating, if any.
    public func lastEntry() -> FocusEntry? {
        guard let row = try? file.rows().last else { return nil }
        return FocusCSV.entry(fromRow: row, dateFormatter: dateFormatter)
    }

    /// Copies the whole log to `destination` (replacing anything there); just
    /// the header if nothing has been recorded.
    @discardableResult
    public func exportCopy(to destination: URL) throws -> URL {
        try file.copy(to: destination)
    }
}
