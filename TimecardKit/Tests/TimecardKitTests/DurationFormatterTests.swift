import XCTest
@testable import TimecardKit

final class DurationFormatterTests: XCTestCase {
    func testFormatsHoursMinutesSeconds() {
        XCTAssertEqual(DurationFormatter.hms(0), "00:00:00")
        XCTAssertEqual(DurationFormatter.hms(5), "00:00:05")
        XCTAssertEqual(DurationFormatter.hms(65), "00:01:05")
        XCTAssertEqual(DurationFormatter.hms(3661), "01:01:01")
    }

    func testHoursAreNotCappedAtTwentyFour() {
        XCTAssertEqual(DurationFormatter.hms(48 * 3600), "48:00:00")
    }

    func testNegativeClampsToZero() {
        XCTAssertEqual(DurationFormatter.hms(-10), "00:00:00")
    }

    func testTruncatesFractionalSeconds() {
        XCTAssertEqual(DurationFormatter.hms(9.99), "00:00:09")
    }

    func testCompactPicksLargestUnits() {
        XCTAssertEqual(DurationFormatter.compact(2 * 3600 + 5 * 60), "2h 5m")
        XCTAssertEqual(DurationFormatter.compact(2 * 3600), "2h")          // drops 0m
        XCTAssertEqual(DurationFormatter.compact(45 * 60), "45m")
        XCTAssertEqual(DurationFormatter.compact(45 * 60 + 30), "45m")     // seconds hidden once minutes show
        XCTAssertEqual(DurationFormatter.compact(30), "30s")
        XCTAssertEqual(DurationFormatter.compact(0), "0s")
    }

    func testCompactClampsNegativeAndTruncates() {
        XCTAssertEqual(DurationFormatter.compact(-10), "0s")
        XCTAssertEqual(DurationFormatter.compact(90.9), "1m")
        XCTAssertEqual(DurationFormatter.compact(48 * 3600), "48h")        // hours uncapped
    }
}
