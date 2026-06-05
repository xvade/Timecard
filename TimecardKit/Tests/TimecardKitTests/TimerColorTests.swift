import XCTest
@testable import TimecardKit

final class TimerColorTests: XCTestCase {
    func testClampsComponents() {
        let c = TimerColor(red: 2, green: -1, blue: 0.5)
        XCTAssertEqual(c.red, 1)
        XCTAssertEqual(c.green, 0)
        XCTAssertEqual(c.blue, 0.5)
    }

    func testLuminanceExtremes() {
        XCTAssertEqual(TimerColor(red: 0, green: 0, blue: 0).luminance, 0, accuracy: 0.0001)
        XCTAssertEqual(TimerColor(red: 1, green: 1, blue: 1).luminance, 1, accuracy: 0.0001)
    }

    func testIsLight() {
        XCTAssertTrue(TimerColor(red: 1, green: 1, blue: 1).isLight)   // white -> dark text
        XCTAssertTrue(TimerColor(red: 1, green: 0.8, blue: 0).isLight) // yellow
        XCTAssertFalse(TimerColor(red: 0, green: 0, blue: 0).isLight)  // black -> light text
        XCTAssertFalse(TimerColor(red: 0, green: 0.48, blue: 1).isLight) // blue
    }

    func testPresetIndexWrapsAndHandlesNegatives() {
        let count = TimerColor.presets.count
        XCTAssertEqual(TimerColor.preset(forIndex: 0), TimerColor.presets[0])
        XCTAssertEqual(TimerColor.preset(forIndex: count), TimerColor.presets[0])
        XCTAssertEqual(TimerColor.preset(forIndex: count + 1), TimerColor.presets[1])
        XCTAssertEqual(TimerColor.preset(forIndex: -1), TimerColor.presets[count - 1])
    }

    func testCodableRoundTrip() throws {
        let original = TimerColor(red: 0.1, green: 0.2, blue: 0.3)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TimerColor.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}
