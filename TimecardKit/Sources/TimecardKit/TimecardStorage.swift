import Foundation

/// Abstraction over where ``TimecardData`` is persisted.
///
/// The store depends on this protocol rather than the file system directly, so
/// tests can inject an in-memory implementation and future versions could swap
/// in iCloud, a database, etc. without touching the business logic.
public protocol TimecardStorage {
    /// Loads saved data, returning an empty document if nothing is stored yet.
    func load() throws -> TimecardData
    /// Persists the given data, overwriting any previous contents.
    func save(_ data: TimecardData) throws
}

// MARK: - File storage

/// Persists ``TimecardData`` as a JSON file on disk.
///
/// Writes are atomic so a crash mid-save can't corrupt the file. Dates are
/// encoded losslessly (as their native numeric form) so values round-trip
/// exactly; the human-readable formatting lives in the CSV export instead.
public final class FileTimecardStorage: TimecardStorage {
    private let url: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(url: URL) {
        self.url = url
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.decoder = JSONDecoder()
    }

    /// Convenience pointing at `timecard.json` in the app's Documents directory,
    /// the standard location for user data that should be backed up.
    public static func documentsStore(filename: String = "timecard.json") -> FileTimecardStorage {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return FileTimecardStorage(url: documents.appendingPathComponent(filename))
    }

    public func load() throws -> TimecardData {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return TimecardData()
        }
        let raw = try Data(contentsOf: url)
        return try decoder.decode(TimecardData.self, from: raw)
    }

    public func save(_ data: TimecardData) throws {
        let raw = try encoder.encode(data)
        try raw.write(to: url, options: .atomic)
    }
}

// MARK: - In-memory storage

/// Non-persistent storage backed by a dictionary, for tests and previews.
public final class InMemoryTimecardStorage: TimecardStorage {
    public private(set) var stored: TimecardData
    /// Number of times ``save(_:)`` was called — handy for asserting that the
    /// store persists when expected (e.g. after each mutation, on autosave).
    public private(set) var saveCount = 0

    public init(initial: TimecardData = TimecardData()) {
        self.stored = initial
    }

    public func load() throws -> TimecardData { stored }

    public func save(_ data: TimecardData) throws {
        stored = data
        saveCount += 1
    }
}
