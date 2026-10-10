import XCTest
@testable import TimecardKit

final class LocationCSVTests: XCTestCase {
    private let utc: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()

    func testHeaderIsTimeLongitudeLatitude() {
        XCTAssertEqual(LocationCSV.header, "time,longitude,latitude")
    }

    func testRowFormatsTimeThenLongitudeThenLatitude() {
        let sample = LocationSample(
            time: Date(timeIntervalSince1970: 1_700_000_000),
            latitude: 47.6543214,
            longitude: -122.3012346
        )
        XCTAssertEqual(
            LocationCSV.row(for: sample, dateFormatter: utc),
            "2023-11-14T22:13:20Z,-122.301235,47.654321"
        )
    }
}

final class LocationLogTests: XCTestCase {
    private var directory: URL!
    private var log: LocationLog!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        log = LocationLog(url: directory.appendingPathComponent("locations.csv"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func lines(of url: URL) throws -> [String] {
        try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
    }

    func testNoFileUntilFirstSample() {
        XCTAssertFalse(log.hasSamples)
    }

    func testFirstAppendWritesHeaderOnce() throws {
        try log.append(LocationSample(time: Date(), latitude: 1, longitude: 2))
        try log.append(LocationSample(time: Date(), latitude: 3, longitude: 4))

        let rows = try lines(of: log.url)
        XCTAssertTrue(log.hasSamples)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0], LocationCSV.header)
        XCTAssertTrue(rows[1].hasSuffix(",2.000000,1.000000"))
        XCTAssertTrue(rows[2].hasSuffix(",4.000000,3.000000"))
    }

    func testExportCopyReplacesExistingFile() throws {
        try log.append(LocationSample(time: Date(), latitude: 1, longitude: 2))
        let destination = directory.appendingPathComponent("export.csv")
        try "stale".write(to: destination, atomically: true, encoding: .utf8)

        try log.exportCopy(to: destination)

        XCTAssertEqual(try lines(of: destination), try lines(of: log.url))
    }
}

final class LocationSamplerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testFirstFixIsAlwaysRecorded() {
        var sampler = LocationSampler(interval: 60)
        XCTAssertTrue(sampler.shouldRecord(at: start))
        XCTAssertEqual(sampler.lastRecorded, start)
    }

    func testFixesInsideTheIntervalAreSkipped() {
        var sampler = LocationSampler(interval: 60)
        XCTAssertTrue(sampler.shouldRecord(at: start))
        XCTAssertFalse(sampler.shouldRecord(at: start.addingTimeInterval(1)))
        XCTAssertFalse(sampler.shouldRecord(at: start.addingTimeInterval(59)))
        XCTAssertTrue(sampler.shouldRecord(at: start.addingTimeInterval(60)))
        XCTAssertEqual(sampler.lastRecorded, start.addingTimeInterval(60))
    }

    func testOutOfOrderFixIsRejected() {
        var sampler = LocationSampler(interval: 60)
        XCTAssertTrue(sampler.shouldRecord(at: start))
        XCTAssertFalse(sampler.shouldRecord(at: start.addingTimeInterval(-120)))
        XCTAssertEqual(sampler.lastRecorded, start)
    }

    func testChangingTheIntervalTakesEffectImmediately() {
        var sampler = LocationSampler(interval: 3600)
        XCTAssertTrue(sampler.shouldRecord(at: start))
        XCTAssertFalse(sampler.shouldRecord(at: start.addingTimeInterval(30)))
        sampler.interval = 15
        XCTAssertTrue(sampler.shouldRecord(at: start.addingTimeInterval(30)))
    }
}
