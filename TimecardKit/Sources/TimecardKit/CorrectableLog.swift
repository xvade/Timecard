import Foundation

/// The part the med and misc logs share: a CSV log kept in time order whose
/// most recent entry can be corrected — deleted, or given a different time —
/// which rewrites the (small) file.
///
/// Rows stay in time order, so "the most recent" is always the last row. Rows
/// that can't be parsed are never dropped, and never moved.
struct CorrectableLog<Entry> {
    let file: AppendOnlyCSVFile
    /// Writes an entry as a row.
    let row: (Entry) -> String
    /// Reads a row back; nil if it is malformed.
    let entry: (String) -> Entry?
    /// When the entry was recorded.
    let time: WritableKeyPath<Entry, Date>

    /// Records an entry. One timed before the latest already recorded is filed
    /// in its place in time.
    func append(_ new: Entry) throws {
        let newRow = row(new)
        if let last = lastEntry(), last[keyPath: time] > new[keyPath: time] {
            var rows = try file.rows()
            rows.insert(newRow, at: insertionIndex(for: new[keyPath: time], in: rows))
            try file.replaceRows(rows)
        } else {
            try file.append(newRow)
        }
    }

    /// The most recent entry, if any.
    func lastEntry() -> Entry? {
        guard let last = try? file.rows().last else { return nil }
        return entry(last)
    }

    /// Deletes the most recent entry and returns it; nil (and no change) if
    /// there is none.
    func removeLast() throws -> Entry? {
        var rows = try file.rows()
        guard let last = rows.popLast(), let removed = entry(last) else { return nil }
        try file.replaceRows(rows)
        return removed
    }

    /// Changes when the most recent entry was recorded and returns it as
    /// stored (times are kept to the second); nil if there is none. If the new
    /// time is before an earlier entry, this one moves to its place in time —
    /// and so stops being the most recent.
    func updateLast(time newTime: Date) throws -> Entry? {
        var rows = try file.rows()
        guard let last = rows.popLast(), var changed = entry(last) else { return nil }
        changed[keyPath: time] = newTime
        let newRow = row(changed)
        rows.insert(newRow, at: insertionIndex(for: newTime, in: rows))
        try file.replaceRows(rows)
        return entry(newRow)
    }

    /// Where a row timed `time` belongs in `rows` (which are in time order):
    /// after every row that is not later than it. A row that can't be read
    /// stays where it is, with the new one after it.
    private func insertionIndex(for newTime: Date, in rows: [String]) -> Int {
        var index = rows.count
        while index > 0, let earlier = entry(rows[index - 1]), earlier[keyPath: time] > newTime {
            index -= 1
        }
        return index
    }
}
