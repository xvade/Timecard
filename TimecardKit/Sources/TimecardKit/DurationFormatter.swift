import Foundation

/// Formats elapsed time for display in the header (e.g. `01:23:45`).
///
/// Kept as a tiny, dependency-free helper so it can be unit-tested and reused
/// anywhere (header, future exports, widgets). Hours are not capped at 24 — a
/// timer left running for two days reads `48:00:00` rather than rolling over.
public enum DurationFormatter {
    /// Renders a duration as `HH:MM:SS`, zero-padded, hours unbounded.
    /// Negative inputs are clamped to zero.
    public static func hms(_ interval: TimeInterval) -> String {
        let total = Int(max(0, interval).rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}
