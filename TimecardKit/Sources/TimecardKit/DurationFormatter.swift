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

    /// A short, glanceable form for cramped labels such as a timeline block's
    /// corner: `2h 5m`, `2h`, `45m`, `30s`. The largest two non-zero units are
    /// shown — hours+minutes, else minutes, else seconds — dropping a trailing
    /// zero unit so it stays terse. Negative inputs clamp to zero (`0s`).
    public static func compact(_ interval: TimeInterval) -> String {
        let total = Int(max(0, interval).rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        } else if minutes > 0 {
            return "\(minutes)m"
        } else {
            return "\(seconds)s"
        }
    }
}
