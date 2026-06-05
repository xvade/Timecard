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
}
