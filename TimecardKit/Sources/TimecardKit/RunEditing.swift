import Foundation

/// The limits on changing when a run starts or ends, in one place: the store
/// applies them to every edit, and History applies the same ones while a
/// handle is being dragged, so what is drawn is what will be saved.
///
/// Two rules, in this order of importance:
/// 1. Runs never overlap: a start can't go before the end of the run before
///    it, and an end can't go past the start of the run after it.
/// 2. A run is at least ``minimumDuration`` long — where rule 1 leaves room. A
///    run squeezed between two neighbors less than a minute apart stays short
///    rather than pushing into one of them.
public enum RunEditing {
    /// The shortest a run can be made by editing it.
    public static let minimumDuration: TimeInterval = 60

    /// Where a run's start lands when moved to `proposed`, its end staying at
    /// `end`. `lowerBound` is the end of the run before it, if any.
    public static func start(
        proposed: Date,
        end: Date,
        lowerBound: Date?,
        minimumDuration: TimeInterval = minimumDuration
    ) -> Date {
        var start = min(proposed, end.addingTimeInterval(-minimumDuration))
        if let lowerBound { start = max(start, lowerBound) }
        return min(start, end)
    }

    /// Where a run's end lands when moved to `proposed`, its start staying at
    /// `start`. `upperBound` is the start of the run after it (or "now"), if any.
    public static func end(
        proposed: Date,
        start: Date,
        upperBound: Date?,
        minimumDuration: TimeInterval = minimumDuration
    ) -> Date {
        var end = max(proposed, start.addingTimeInterval(minimumDuration))
        if let upperBound { end = min(end, upperBound) }
        return max(end, start)
    }

    /// Both ends at once, for an edit that sets them together: each is first
    /// brought inside the neighbors, then the minimum length is made up by
    /// moving the end later and, if a neighbor is in the way, the start earlier.
    /// Returns nil when the neighbors leave no room at all.
    public static func interval(
        start proposedStart: Date,
        end proposedEnd: Date,
        lowerBound: Date?,
        upperBound: Date?,
        minimumDuration: TimeInterval = minimumDuration
    ) -> (start: Date, end: Date)? {
        var start = min(proposedStart, proposedEnd)
        var end = max(proposedStart, proposedEnd)
        if let lowerBound { start = max(start, lowerBound) }
        if let upperBound { end = min(end, upperBound) }
        if end.timeIntervalSince(start) < minimumDuration {
            end = self.end(proposed: end, start: start, upperBound: upperBound, minimumDuration: minimumDuration)
            start = self.start(proposed: start, end: end, lowerBound: lowerBound, minimumDuration: minimumDuration)
        }
        return end > start ? (start, end) : nil
    }
}
