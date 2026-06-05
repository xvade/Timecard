import Foundation

/// Converts completed ``TimeEntry`` values into RFC 4180-style CSV text.
///
/// Each row represents a single run of a timer. Columns:
///
/// | Column             | Meaning                                   |
/// |--------------------|-------------------------------------------|
/// | `timer_name`       | Name of the timer when the run was logged |
/// | `started_at`       | ISO 8601 timestamp the run started        |
/// | `stopped_at`       | ISO 8601 timestamp the run stopped        |
/// | `duration_seconds` | Whole seconds between start and stop       |
///
/// Timestamps default to ISO 8601 with the local time-zone offset (e.g.
/// `2026-06-05T09:00:00-07:00`), which is both human-readable and unambiguous
/// when opened in a spreadsheet on your laptop. Only completed runs are
/// exported; a timer that is still running has no stop time and is omitted.
public enum CSVExporter {
    /// Column header row, also documenting the schema for anyone reading the file.
    public static let header = "timer_name,started_at,stopped_at,duration_seconds"

    /// Builds the full CSV document (header + one row per entry, sorted by start
    /// time ascending). The returned string ends with a trailing newline.
    public static func makeCSV(
        from entries: [TimeEntry],
        dateFormatter: ISO8601DateFormatter = .timecardDefault
    ) -> String {
        var lines = [header]
        for entry in entries.sorted(by: { $0.startedAt < $1.startedAt }) {
            let fields = [
                escapeField(entry.timerName),
                dateFormatter.string(from: entry.startedAt),
                dateFormatter.string(from: entry.stoppedAt),
                String(Int(entry.duration.rounded())),
            ]
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Writes the CSV for `entries` to `url` as UTF-8. Used by the app to stage a
    /// file for the share sheet; exposed here so it can be exercised in tests.
    @discardableResult
    public static func write(
        entries: [TimeEntry],
        to url: URL,
        dateFormatter: ISO8601DateFormatter = .timecardDefault
    ) throws -> URL {
        let csv = makeCSV(from: entries, dateFormatter: dateFormatter)
        try csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Escapes a single field per RFC 4180: if it contains a comma, double
    /// quote, or newline, it is wrapped in double quotes with internal quotes
    /// doubled. Otherwise it is returned unchanged.
    static func escapeField(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else {
            return value
        }
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}

public extension ISO8601DateFormatter {
    /// Shared formatter producing local-time ISO 8601 strings with offset.
    static let timecardDefault: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .current
        return formatter
    }()
}
