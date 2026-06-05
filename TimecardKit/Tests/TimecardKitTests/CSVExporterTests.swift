import XCTest
@testable import TimecardKit

/// Verifies CSV formatting, ordering, and RFC 4180 escaping.
final class CSVExporterTests: XCTestCase {
    /// Fixed-zone formatter so timestamp assertions are stable regardless of the
    /// machine running the tests.
    private let utc: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    private func entry(
        name: String,
        start: TimeInterval,
        durationSeconds: TimeInterval,
        id: UUID = UUID()
    ) -> TimeEntry {
        let started = Date(timeIntervalSince1970: start)
        return TimeEntry(
            timerID: id,
            timerName: name,
            startedAt: started,
            stoppedAt: started.addingTimeInterval(durationSeconds)
        )
    }

    func testHeaderOnlyWhenNoEntries() {
        let csv = CSVExporter.makeCSV(from: [], dateFormatter: utc)
        XCTAssertEqual(csv, CSVExporter.header + "\n")
        XCTAssertEqual(CSVExporter.header, "timer_id,timer_name,started_at,stopped_at,duration_seconds")
    }

    func testRowFormatIncludesIdAndDuration() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let csv = CSVExporter.makeCSV(
            from: [entry(name: "Work/Meetings/Standup", start: 1_700_000_000, durationSeconds: 3661, id: id)],
            dateFormatter: utc
        )
        let expected = """
        timer_id,timer_name,started_at,stopped_at,duration_seconds
        11111111-2222-3333-4444-555555555555,Work/Meetings/Standup,2023-11-14T22:13:20Z,2023-11-14T23:14:21Z,3661

        """
        XCTAssertEqual(csv, expected)
    }

    func testEntriesAreSortedByStartTime() {
        let later = entry(name: "Later", start: 2_000, durationSeconds: 10)
        let earlier = entry(name: "Earlier", start: 1_000, durationSeconds: 10)
        let csv = CSVExporter.makeCSV(from: [later, earlier], dateFormatter: utc)
        // Column index 1 is timer_name (0 is timer_id).
        let names = csv
            .split(separator: "\n")
            .dropFirst()                      // skip header
            .map { row -> String in
                let cols = row.split(separator: ",", omittingEmptySubsequences: false)
                return cols.count > 1 ? String(cols[1]) : ""
            }
        XCTAssertEqual(names, ["Earlier", "Later"])
    }

    func testStableIdLetsRenamedTimerRunsBeGrouped() {
        // Same id, different (folder) names over time -> still groupable by id.
        let id = UUID()
        let csv = CSVExporter.makeCSV(
            from: [
                entry(name: "Work/Standup", start: 1_000, durationSeconds: 10, id: id),
                entry(name: "Work/Meetings/Standup", start: 2_000, durationSeconds: 10, id: id),
            ],
            dateFormatter: utc
        )
        let idColumns = csv
            .split(separator: "\n")
            .dropFirst()
            .map { String($0.split(separator: ",")[0]) }
        XCTAssertEqual(idColumns, [id.uuidString, id.uuidString])
    }

    func testNamesWithCommasAndQuotesAreEscaped() {
        XCTAssertEqual(CSVExporter.escapeField("Plain"), "Plain")
        XCTAssertEqual(CSVExporter.escapeField("Work, Email"), "\"Work, Email\"")
        XCTAssertEqual(CSVExporter.escapeField("Say \"hi\""), "\"Say \"\"hi\"\"\"")
        XCTAssertEqual(CSVExporter.escapeField("line\nbreak"), "\"line\nbreak\"")
    }

    func testWriteProducesReadableFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("export-test-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: url) }

        try CSVExporter.write(
            entries: [entry(name: "Work", start: 1_700_000_000, durationSeconds: 60)],
            to: url,
            dateFormatter: utc
        )
        let contents = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(contents.hasPrefix(CSVExporter.header))
        XCTAssertTrue(contents.contains(",Work,"))
        XCTAssertTrue(contents.contains(",60\n"))
    }
}
