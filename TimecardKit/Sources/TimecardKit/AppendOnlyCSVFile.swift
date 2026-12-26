import Foundation

/// A CSV file that only ever grows: created with its header on the first
/// append, then extended one row at a time. Backs the logs that accumulate
/// outside ``TimecardData`` (locations, moods, focus, meds, misc), where rewriting the whole
/// document on every change — as the store does — would be wasteful.
public final class AppendOnlyCSVFile {
    public let url: URL
    /// Column header row, written once when the file is created.
    public let header: String

    public init(url: URL, header: String) {
        self.url = url
        self.header = header
    }

    /// Whether at least one row has been written.
    public var exists: Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Appends one row (no trailing newline), creating the file with its header
    /// first if needed.
    public func append(_ row: String) throws {
        let line = row + "\n"
        guard exists else {
            try (header + "\n" + line).write(to: url, atomically: true, encoding: .utf8)
            return
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line.utf8))
    }

    /// The data rows (header excluded), oldest first. Reads the whole file, so
    /// meant for small logs.
    public func rows() throws -> [String] {
        guard exists else { return [] }
        return try String(contentsOf: url, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .dropFirst()
            .map(String.init)
    }

    /// Replaces every data row with `rows`, keeping the header. The one
    /// exception to "only ever grows": it exists so the med and misc logs' latest
    /// entry can be corrected. Written atomically, so a failure leaves the old file.
    public func replaceRows(_ rows: [String]) throws {
        let text = ([header] + rows).map { $0 + "\n" }.joined()
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Copies the file to `destination`, replacing anything there. With nothing
    /// recorded yet, writes just the header, so an export always has every file.
    @discardableResult
    public func copy(to destination: URL) throws -> URL {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        if exists {
            try fileManager.copyItem(at: url, to: destination)
        } else {
            try (header + "\n").write(to: destination, atomically: true, encoding: .utf8)
        }
        return destination
    }
}
