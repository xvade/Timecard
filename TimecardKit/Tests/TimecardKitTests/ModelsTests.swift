import XCTest
@testable import TimecardKit

/// Covers model conveniences and the forward/backward-compatible persistence
/// format.
final class ModelsTests: XCTestCase {
    func testTimeEntryDuration() {
        let start = Date(timeIntervalSince1970: 0)
        let entry = TimeEntry(
            timerID: UUID(),
            timerName: "Work",
            startedAt: start,
            stoppedAt: start.addingTimeInterval(125)
        )
        XCTAssertEqual(entry.duration, 125)
    }

    func testActiveRunElapsedAndEntryConversion() {
        let start = Date(timeIntervalSince1970: 1_000)
        let run = ActiveRun(timerID: UUID(), timerName: "Work", startedAt: start)
        XCTAssertEqual(run.elapsed(asOf: start.addingTimeInterval(30)), 30)
        XCTAssertEqual(run.elapsed(asOf: start.addingTimeInterval(-5)), 0, "never negative")

        let entry = run.makeEntry(stoppedAt: start.addingTimeInterval(30))
        XCTAssertEqual(entry.timerID, run.timerID)
        XCTAssertEqual(entry.duration, 30)
    }

    func testTimecardDataRoundTripsThroughJSON() throws {
        let timer = TimerDefinition(name: "Work")
        let entry = TimeEntry(
            timerID: timer.id,
            timerName: "Work",
            startedAt: Date(timeIntervalSince1970: 10),
            stoppedAt: Date(timeIntervalSince1970: 70)
        )
        let original = TimecardData(
            timers: [timer],
            entries: [entry],
            activeRun: ActiveRun(timerID: timer.id, timerName: "Work", startedAt: Date(timeIntervalSince1970: 100))
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TimecardData.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testDecodingToleratesMissingFields() throws {
        // An older/partial file with only some keys should still load, with the
        // rest defaulted — this is what keeps the format extensible.
        let json = Data(#"{"schemaVersion":1}"#.utf8)
        let decoded = try JSONDecoder().decode(TimecardData.self, from: json)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertTrue(decoded.timers.isEmpty)
        XCTAssertTrue(decoded.entries.isEmpty)
        XCTAssertNil(decoded.activeRun)
    }

    func testTimerDefinitionWithoutColorDecodesToDefault() throws {
        // A timer saved before colors existed (no "color" key) must still load.
        let json = Data(#"{"id":"00000000-0000-0000-0000-000000000001","name":"Work","createdAt":0}"#.utf8)
        let decoded = try JSONDecoder().decode(TimerDefinition.self, from: json)
        XCTAssertEqual(decoded.name, "Work")
        XCTAssertEqual(decoded.color, TimerColor.default)
    }

    func testDecodingEmptyObjectUsesDefaults() throws {
        let decoded = try JSONDecoder().decode(TimecardData.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.schemaVersion, TimecardData.currentSchemaVersion)
    }
}
