import Foundation

/// One recorded position: when it was taken and where.
public struct LocationSample: Equatable {
    public var time: Date
    public var latitude: Double
    public var longitude: Double

    public init(time: Date, latitude: Double, longitude: Double) {
        self.time = time
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// The location history's CSV format. Columns:
///
/// | Column      | Example                     | Meaning                                  |
/// |-------------|-----------------------------|------------------------------------------|
/// | `time`      | `2026-06-05T09:00:00-07:00` | ISO 8601, local time with offset         |
/// | `longitude` | `-122.301234`               | Decimal degrees, 6 places (~0.1 m)       |
/// | `latitude`  | `47.654321`                 | Decimal degrees, 6 places (~0.1 m)       |
///
/// Locations are kept apart from ``TimecardData`` (and its JSON backup): they
/// accumulate constantly, and the store rewrites its whole document on every
/// change. The CSV *is* the storage, appended to one row at a time.
public enum LocationCSV {
    /// Column header row, also documenting the schema for anyone reading the file.
    public static let header = "time,longitude,latitude"

    /// One CSV row (no trailing newline) for `sample`.
    public static func row(
        for sample: LocationSample,
        dateFormatter: ISO8601DateFormatter = .timecardDefault
    ) -> String {
        [
            dateFormatter.string(from: sample.time),
            String(format: "%.6f", sample.longitude),
            String(format: "%.6f", sample.latitude),
        ].joined(separator: ",")
    }
}

/// Append-only, on-disk location history in ``LocationCSV`` format. The file is
/// created (with its header) on the first append.
public final class LocationLog {
    public let url: URL
    private let dateFormatter: ISO8601DateFormatter

    public init(url: URL, dateFormatter: ISO8601DateFormatter = .timecardDefault) {
        self.url = url
        self.dateFormatter = dateFormatter
    }

    /// The log in the app's Documents directory, beside the other backups, so it
    /// is browsable in the Files app and Finder.
    public static func documentsLog(filename: String = "Timecard-Locations.csv") -> LocationLog {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return LocationLog(url: documents.appendingPathComponent(filename))
    }

    /// Whether at least one sample has been recorded.
    public var hasSamples: Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Appends one row, creating the file with its header first if needed.
    public func append(_ sample: LocationSample) throws {
        let line = LocationCSV.row(for: sample, dateFormatter: dateFormatter) + "\n"
        guard FileManager.default.fileExists(atPath: url.path) else {
            try (LocationCSV.header + "\n" + line).write(to: url, atomically: true, encoding: .utf8)
            return
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line.utf8))
    }

    /// Copies the whole log to `destination` (replacing anything there), e.g. to
    /// stage a timestamped file for the share sheet.
    @discardableResult
    public func exportCopy(to destination: URL) throws -> URL {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.copyItem(at: url, to: destination)
        return destination
    }
}

/// Decides which incoming location fixes get recorded. The location hardware
/// reports far more often than anyone wants stored, so only a fix arriving at
/// least ``interval`` after the last recorded one is kept — the user's "polling
/// frequency".
public struct LocationSampler {
    /// The frequencies offered in Settings, in seconds.
    public static let intervalOptions: [TimeInterval] = [15, 30, 60, 300, 900, 1800, 3600]
    /// One sample a minute unless the user picks otherwise.
    public static let defaultInterval: TimeInterval = 60

    /// Minimum spacing between recorded samples, in seconds.
    public var interval: TimeInterval
    /// Time of the last fix accepted, or nil before the first.
    public private(set) var lastRecorded: Date?

    public init(interval: TimeInterval = LocationSampler.defaultInterval, lastRecorded: Date? = nil) {
        self.interval = interval
        self.lastRecorded = lastRecorded
    }

    /// Whether a fix taken at `time` should be recorded; if so, it becomes the
    /// new ``lastRecorded``. Fixes that arrive out of order (older than the last
    /// recorded one) are always rejected.
    public mutating func shouldRecord(at time: Date) -> Bool {
        if let last = lastRecorded, time.timeIntervalSince(last) < interval {
            return false
        }
        lastRecorded = time
        return true
    }
}
