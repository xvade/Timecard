import Foundation

/// Abstraction over where ``TimecardData`` is persisted.
///
/// The store depends on this protocol rather than the file system directly, so
/// tests can inject an in-memory implementation and future versions could swap
/// in iCloud, a database, etc. without touching the business logic.
public protocol TimecardStorage {
    /// Loads saved data, returning an empty document if nothing is stored yet.
    /// Throws when something *is* stored but can't be read or understood — the
    /// caller must then not ``save(_:)`` over it (see ``setAsideStoredData()``).
    func load() throws -> TimecardData
    /// Persists the given data, overwriting any previous contents.
    func save(_ data: TimecardData) throws
    /// Moves whatever is currently stored out of the way, keeping it, so the
    /// next ``save(_:)`` starts afresh. Used before replacing data that could
    /// not be loaded, so the unreadable original is never destroyed. Does
    /// nothing when nothing is stored.
    func setAsideStoredData() throws
    /// Keeps an untouched copy of whatever is currently stored, beside it,
    /// leaving the original in place. `tag` says what the copy is (`"v1"` for a
    /// file about to be rewritten in a newer shape). Does nothing when nothing
    /// is stored.
    func keepCopyOfStoredData(tag: String) throws
}

public extension TimecardStorage {
    /// Storage with nothing on disk has nothing to copy.
    func keepCopyOfStoredData(tag: String) throws {}
}

// MARK: - File storage

/// Persists ``TimecardData`` as a JSON file on disk.
///
/// Writes are atomic so a crash mid-save can't corrupt the file. Dates are
/// encoded losslessly (as their native numeric form) so values round-trip
/// exactly; the human-readable formatting lives in the CSV export instead.
///
/// The file can be replaced behind the app's back (copied over in the Files
/// app, restored by a sync tool). The storage remembers what the file looked
/// like when it last read or wrote it; if it looks different when the next save
/// comes, the file found there is first copied aside
/// (`<name>-replaced-<date>-<time>.<ext>`), so a save never silently destroys
/// a file this app didn't write.
public final class FileTimecardStorage: TimecardStorage {
    private let url: URL
    private let decoder = JSONDecoder()

    /// What the file looked like when this storage last touched it.
    private enum Seen: Equatable {
        /// Not read or written yet: nothing to compare with.
        case unknown
        case missing
        case file(modified: Date, size: Int)
    }
    private var lastSeen = Seen.unknown
    /// The bytes last read or written, as a hash (good within one run of the
    /// app, which is all it is used for): a file whose date changed but whose
    /// content didn't has not been replaced.
    private var lastSeenContent: Int?

    private func currentState() -> Seen {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attributes[.modificationDate] as? Date,
              let size = (attributes[.size] as? NSNumber)?.intValue else { return .missing }
        return .file(modified: modified, size: size)
    }

    public init(url: URL) {
        self.url = url
    }

    /// Convenience pointing at `timecard.json` in the app's Documents directory,
    /// the standard location for user data that should be backed up.
    public static func documentsStore(filename: String = "timecard.json") -> FileTimecardStorage {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return FileTimecardStorage(url: documents.appendingPathComponent(filename))
    }

    public func load() throws -> TimecardData {
        guard FileManager.default.fileExists(atPath: url.path) else {
            lastSeen = .missing
            lastSeenContent = nil
            return TimecardData()
        }
        let state = currentState()
        let raw = try Data(contentsOf: url)
        let decoded = try decoder.decode(TimecardData.self, from: raw)
        lastSeen = state
        lastSeenContent = raw.hashValue
        return decoded
    }

    public func save(_ data: TimecardData) throws {
        let encoded = try data.encodedJSON()
        // A file this storage didn't leave there: keep it before writing.
        let state = currentState()
        if lastSeen != .unknown, state != .missing, state != lastSeen,
           (try? Data(contentsOf: url))?.hashValue != lastSeenContent {
            try FileManager.default.copyItem(at: url, to: sibling(tagged: "replaced"))
        }
        try encoded.write(to: url, options: .atomic)
        lastSeen = currentState()
        lastSeenContent = encoded.hashValue
    }

    /// Renames the file to `<name>-unreadable-<yyyyMMdd-HHmmss>.<ext>` beside
    /// itself (so it stays visible in the Files app).
    public func setAsideStoredData() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.moveItem(at: url, to: sibling(tagged: "unreadable"))
        lastSeen = .missing
        lastSeenContent = nil
    }

    /// Copies the file to `<name>-<tag>-<yyyyMMdd-HHmmss>.<ext>` beside itself.
    public func keepCopyOfStoredData(tag: String) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.copyItem(at: url, to: sibling(tagged: tag))
    }

    private func sibling(tagged tag: String) -> URL {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let name = url.deletingPathExtension().lastPathComponent
            + "-" + tag + "-" + stamp.string(from: Date())
        return url.deletingLastPathComponent()
            .appendingPathComponent(name)
            .appendingPathExtension(url.pathExtension)
    }
}

// MARK: - In-memory storage

/// Non-persistent storage holding the document in memory, for tests and
/// previews. It can be told to fail, to exercise the store's error handling.
public final class InMemoryTimecardStorage: TimecardStorage {
    public private(set) var stored: TimecardData
    /// Number of times ``save(_:)`` succeeded — handy for asserting that the
    /// store persists when expected (e.g. after each mutation, on autosave).
    public private(set) var saveCount = 0
    /// Number of times ``setAsideStoredData()`` was called.
    public private(set) var setAsideCount = 0
    /// When set, ``load()`` throws it — as if the stored file were unreadable.
    public var loadError: Error?
    /// When set, ``save(_:)`` throws it and stores nothing.
    public var saveError: Error?

    public init(initial: TimecardData = TimecardData()) {
        self.stored = initial
    }

    public func load() throws -> TimecardData {
        if let loadError { throw loadError }
        return stored
    }

    public func save(_ data: TimecardData) throws {
        if let saveError { throw saveError }
        stored = data
        saveCount += 1
    }

    /// The tags ``keepCopyOfStoredData(tag:)`` was called with.
    public private(set) var keptCopies: [String] = []

    public func keepCopyOfStoredData(tag: String) throws {
        keptCopies.append(tag)
    }

    public func setAsideStoredData() throws {
        setAsideCount += 1
    }
}
