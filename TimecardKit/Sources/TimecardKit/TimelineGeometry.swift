import Foundation

/// Vertical geometry of the history timeline, measured in real elapsed hours
/// from the top (the first loaded day's local midnight).
///
/// Everything on the timeline — run blocks, edit handles, the day grids, the
/// "now" line, taps — must share this one axis. Days are *not* all 24 hours: the
/// day DST ends is 25 hours long and the day it starts is 23, so each day's
/// height comes from its actual length. Stacking fixed 24-hour days would drift
/// one hour away from the runs (which are placed by elapsed time) after every
/// transition.
public struct TimelineGeometry: Equatable {
    /// Loaded days (local midnights), oldest first.
    public let days: [Date]
    /// Hours from the top to the start of each day, plus a final entry for the
    /// end of the last day; `count == days.count + 1`.
    private let boundaries: [Double]

    public init(days: [Date], calendar: Calendar = .current) {
        self.days = days
        guard let origin = days.first else {
            boundaries = [0]
            return
        }
        var boundaries = days.map { $0.timeIntervalSince(origin) / 3600 }
        let lastEnd = days.last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
        boundaries.append((lastEnd ?? days[days.count - 1].addingTimeInterval(86_400))
            .timeIntervalSince(origin) / 3600)
        self.boundaries = boundaries
    }

    /// The top of the timeline (the first day's midnight).
    public var origin: Date? { days.first }

    /// Total height of all loaded days, in hours.
    public var totalHours: Double { boundaries[boundaries.count - 1] }

    /// Position of `date`, in hours from the top.
    public func hours(at date: Date) -> Double {
        guard let origin else { return 0 }
        return date.timeIntervalSince(origin) / 3600
    }

    /// How many hours were added above what used to be the top of the timeline
    /// (`previousOrigin`): what the scroll offset has to move by for the view to
    /// stay where it was. Zero when nothing was added at the top — in particular
    /// when the timeline only grew at the bottom, as it does at midnight.
    public func hoursAddedAbove(_ previousOrigin: Date?) -> Double {
        guard let previousOrigin else { return 0 }
        return max(0, hours(at: previousOrigin))
    }

    /// The instant at `hours` from the top.
    public func date(atHours hours: Double) -> Date? {
        origin?.addingTimeInterval(hours * 3600)
    }

    /// Where day `index` starts, in hours from the top.
    public func startHours(ofDay index: Int) -> Double {
        boundaries[min(max(0, index), boundaries.count - 1)]
    }

    /// Length of day `index` in hours: 24, or 23/25 across a DST change.
    public func lengthInHours(ofDay index: Int) -> Double {
        guard days.indices.contains(index) else { return 0 }
        return boundaries[index + 1] - boundaries[index]
    }

    /// Index of the day containing `hours`, clamped to the loaded days.
    public func dayIndex(atHours hours: Double) -> Int {
        guard !days.isEmpty else { return 0 }
        // Last boundary at or below `hours` (binary search; boundaries ascend).
        var low = 0, high = days.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if boundaries[mid] <= hours { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// The hour lines of the day starting at `dayStart`: one instant per elapsed
    /// hour, labeled by whatever the local clock reads then. A fall-back day has
    /// 25 (its 1 AM appears twice); a spring-forward day has 23 (no 2 AM).
    public static func hourMarks(forDayStarting dayStart: Date, calendar: Calendar = .current) -> [Date] {
        let end = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let count = Int((end.timeIntervalSince(dayStart) / 3600).rounded(.up))
        return (0..<count).map { dayStart.addingTimeInterval(Double($0) * 3600) }
    }
}
