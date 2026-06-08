import Foundation

/// One timer run as it appears on a single day's timeline, clipped to that day.
///
/// A run that crosses midnight is represented as two `DayEvent`s — one on each
/// day — each clipped to its day's bounds, with `continuesFromPreviousDay` /
/// `continuesIntoNextDay` marking the cut so the UI can show it visually. This
/// is what lets the history screen render a Calendar-style single-day column.
public struct DayEvent: Identifiable, Equatable {
    /// Unique within a rendered timeline (combines the source run and the day,
    /// so the two halves of a midnight-spanning run get distinct ids).
    public let id: String
    /// The completed ``TimeEntry`` this block came from, or `nil` for the live
    /// in-progress run (which isn't a recorded entry yet). Used to edit the run.
    public let entryID: UUID?
    /// The timer this run belongs to (stable across renames); used to look up
    /// the run's color, and to tie back to history when editing arrives.
    public let timerID: UUID
    /// The timer's full path/name as recorded for this run.
    public let timerName: String
    /// Start, clipped to the day (≥ the day's midnight).
    public let start: Date
    /// End, clipped to the day (≤ the next midnight).
    public let end: Date
    /// The run actually began on an earlier day (clipped at this day's start).
    public let continuesFromPreviousDay: Bool
    /// The run actually ends on a later day (clipped at this day's end).
    public let continuesIntoNextDay: Bool
    /// This block is the currently-running timer (its end is "now").
    public let isInProgress: Bool

    /// Length of the visible (clipped) block in seconds.
    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// Pure functions that arrange runs onto day timelines. Kept in the kit (no UI)
/// so the clipping/midnight rules are unit-tested independently of the views.
public enum HistoryLayout {
    /// The ``DayEvent``s that fall on the day beginning at `dayStart` (a local
    /// midnight), built from completed `entries` plus an optional in-progress
    /// `activeRun` (treated as ending at `now`). Results are clipped to the day
    /// and sorted by start time.
    public static func events(
        from entries: [TimeEntry],
        activeRun: ActiveRun? = nil,
        now: Date = Date(),
        onDayStarting dayStart: Date,
        calendar: Calendar = .current
    ) -> [DayEvent] {
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }

        // Normalize completed runs and the live run into a common shape.
        struct Run { let id: String; let entryID: UUID?; let timerID: UUID; let name: String; let start: Date; let stop: Date; let inProgress: Bool }
        var runs = entries.map {
            Run(id: $0.id.uuidString, entryID: $0.id, timerID: $0.timerID, name: $0.timerName,
                start: $0.startedAt, stop: $0.stoppedAt, inProgress: false)
        }
        if let run = activeRun, now > run.startedAt {
            runs.append(Run(id: "active-\(run.timerID.uuidString)", entryID: nil, timerID: run.timerID,
                            name: run.timerName, start: run.startedAt, stop: now, inProgress: true))
        }

        var result: [DayEvent] = []
        for run in runs {
            // Overlap with [dayStart, dayEnd)?
            guard run.stop > dayStart, run.start < dayEnd else { continue }
            let clippedStart = max(run.start, dayStart)
            let clippedEnd = min(run.stop, dayEnd)
            guard clippedEnd > clippedStart else { continue } // drop zero-length slivers
            result.append(DayEvent(
                id: "\(run.id)@\(Int(dayStart.timeIntervalSinceReferenceDate))",
                entryID: run.entryID,
                timerID: run.timerID,
                timerName: run.name,
                start: clippedStart,
                end: clippedEnd,
                continuesFromPreviousDay: run.start < dayStart,
                continuesIntoNextDay: run.stop > dayEnd,
                isInProgress: run.inProgress
            ))
        }
        return result.sorted { $0.start < $1.start }
    }
}
