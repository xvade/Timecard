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

/// One whole timer run positioned on the continuous, multi-day timeline — *not*
/// split at midnight. The history screen draws each as a single block, so a run
/// that spans a day boundary stays one block, with the boundary shown as a line
/// drawn across it (see ``dayBoundaries``). Contrast with ``DayEvent``, which
/// clips a run into one piece per day.
public struct TimelineRun: Identifiable, Equatable {
    /// Unique within a rendered timeline (the source run's id).
    public let id: String
    /// The completed ``TimeEntry`` this came from, or `nil` for the live
    /// in-progress run (which isn't a recorded entry yet).
    public let entryID: UUID?
    /// The timer this run belongs to (stable across renames); used for color.
    public let timerID: UUID
    /// The timer's full path/name as recorded for this run.
    public let timerName: String
    /// The run's true start (clamped up to `notBefore` if one was given), not
    /// clipped to any day.
    public let start: Date
    /// The run's true end (the active run ends at `now`), not clipped to any day.
    public let end: Date
    /// This block is the currently-running timer (its end is "now").
    public let isInProgress: Bool
    /// Local midnights strictly inside `(start, end)` — where a day-boundary line
    /// should cross this block — ascending.
    public let dayBoundaries: [Date]

    /// Length of the whole run in seconds.
    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// Pure functions that arrange runs onto day timelines. Kept in the kit (no UI)
/// so the clipping/midnight rules are unit-tested independently of the views.
public enum HistoryLayout {
    /// The shortest an in-progress run is allowed to appear on the timeline. A
    /// run under a minute old would otherwise draw as a sliver too small to tap;
    /// its displayed end is pushed out so it renders as at least this long,
    /// keeping the running block easy to select. Purely visual — the recorded
    /// duration on stop is unaffected.
    public static let minimumInProgressDisplayDuration: TimeInterval = 60

    /// The smallest height, in points, the running block is drawn at: the
    /// standard minimum for something meant to be tapped.
    public static let minimumInProgressDisplayPoints: Double = 44

    /// How long an in-progress run must be drawn so that it is at least
    /// `minimumPoints` tall at a zoom of `hourHeight` points per hour, and never
    /// less than ``minimumInProgressDisplayDuration``. Zoomed out to 16 points an
    /// hour, 44 points is 2 h 45 min: a timer started a minute ago is drawn that
    /// long (past "now", into the empty future) so it can still be tapped.
    public static func minimumInProgressDisplayDuration(
        hourHeight: Double,
        minimumPoints: Double = minimumInProgressDisplayPoints
    ) -> TimeInterval {
        guard hourHeight > 0 else { return minimumInProgressDisplayDuration }
        return max(minimumInProgressDisplayDuration, minimumPoints / hourHeight * 3600)
    }

    /// The end an in-progress run should be drawn to: `now`, but never less than
    /// ``minimumInProgressDisplayDuration`` after it started.
    private static func displayEnd(
        forRunStartedAt start: Date, now: Date, minimum: TimeInterval
    ) -> Date {
        max(now, start.addingTimeInterval(minimum))
    }

    /// The ``DayEvent``s that fall on the day beginning at `dayStart` (a local
    /// midnight), built from completed `entries` plus an optional in-progress
    /// `activeRun`. The live run is treated as ending at `now`, but never drawn
    /// shorter than `minimumInProgressDuration` (so a just-started timer stays
    /// tappable). Results are clipped to the day and sorted by start time.
    public static func events(
        from entries: [TimeEntry],
        activeRun: ActiveRun? = nil,
        now: Date = Date(),
        minimumInProgressDuration: TimeInterval = minimumInProgressDisplayDuration,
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
        if let run = activeRun {
            let stop = displayEnd(forRunStartedAt: run.startedAt, now: now, minimum: minimumInProgressDuration)
            runs.append(Run(id: "active-\(run.timerID.uuidString)", entryID: nil, timerID: run.timerID,
                            name: run.timerName, start: run.startedAt, stop: stop, inProgress: true))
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

    /// Whole runs placed on the continuous timeline: completed `entries` plus an
    /// optional in-progress `activeRun` (which ends at `now`, but is never drawn
    /// shorter than `minimumInProgressDuration` so it stays tappable). Unlike
    /// ``events(from:activeRun:now:onDayStarting:calendar:)`` nothing is split at
    /// midnight, so a run that crosses a day boundary is one ``TimelineRun`` that
    /// carries the boundaries it crosses (for drawing a line across the block).
    ///
    /// `notBefore` (the top of the loaded range) drops runs that end at/before it
    /// and clamps a run that began earlier up to it, so positions stay within the
    /// rendered content. Results are sorted by start time.
    public static func timelineRuns(
        from entries: [TimeEntry],
        activeRun: ActiveRun? = nil,
        now: Date = Date(),
        minimumInProgressDuration: TimeInterval = minimumInProgressDisplayDuration,
        notBefore: Date? = nil,
        calendar: Calendar = .current
    ) -> [TimelineRun] {
        struct Run { let id: String; let entryID: UUID?; let timerID: UUID; let name: String; let start: Date; let stop: Date; let inProgress: Bool }
        var runs = entries.map {
            Run(id: $0.id.uuidString, entryID: $0.id, timerID: $0.timerID, name: $0.timerName,
                start: $0.startedAt, stop: $0.stoppedAt, inProgress: false)
        }
        if let run = activeRun {
            let stop = displayEnd(forRunStartedAt: run.startedAt, now: now, minimum: minimumInProgressDuration)
            runs.append(Run(id: "active-\(run.timerID.uuidString)", entryID: nil, timerID: run.timerID,
                            name: run.timerName, start: run.startedAt, stop: stop, inProgress: true))
        }

        var result: [TimelineRun] = []
        for run in runs {
            let start = notBefore.map { max(run.start, $0) } ?? run.start
            guard run.stop > start else { continue }
            result.append(TimelineRun(
                id: run.id,
                entryID: run.entryID,
                timerID: run.timerID,
                timerName: run.name,
                start: start,
                end: run.stop,
                isInProgress: run.inProgress,
                dayBoundaries: dayBoundaries(from: start, to: run.stop, calendar: calendar)
            ))
        }
        return result.sorted { $0.start < $1.start }
    }

    /// The runs among `entries` that overlap `window`. History only draws the
    /// few days around the viewport, and does so again on every frame of a
    /// pinch; picking those runs out first means the costly part of placing a
    /// run (calendar arithmetic, sorting) is done for a handful instead of for
    /// the whole history.
    ///
    /// One comparison pass over every run, on purpose: it assumes neither that
    /// the runs are in order nor that they don't overlap, so a run that should
    /// not exist (one spanning months, across others) is still shown and can be
    /// found and fixed.
    public static func entries(_ entries: [TimeEntry], overlapping window: Range<Date>) -> [TimeEntry] {
        entries.filter { $0.stoppedAt > window.lowerBound && $0.startedAt < window.upperBound }
    }

    /// Local midnights strictly between `start` and `end` (both exclusive) — the
    /// day boundaries that fall *inside* a run. A run wholly within one day yields
    /// `[]`; a run ending exactly at midnight does not include that midnight.
    static func dayBoundaries(from start: Date, to end: Date, calendar: Calendar) -> [Date] {
        guard end > start else { return [] }
        var result: [Date] = []
        var midnight = calendar.startOfDay(for: start)
        // Step to the first midnight strictly after `start`.
        if midnight <= start {
            guard let next = calendar.date(byAdding: .day, value: 1, to: midnight) else { return result }
            midnight = next
        }
        while midnight < end {
            result.append(midnight)
            guard let next = calendar.date(byAdding: .day, value: 1, to: midnight) else { break }
            midnight = next
        }
        return result
    }
}
