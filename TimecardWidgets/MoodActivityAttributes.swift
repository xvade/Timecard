import ActivityKit
import Foundation

/// The "time since last mood" Live Activity. Compiled into both the app (which
/// starts it) and the TimecardWidgets extension (which draws it).
///
/// The elapsed time is rendered by the system from `lastMoodAt` (relative and
/// timer `Text` styles), so the banner keeps counting without any updates.
struct MoodActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When the most recent mood rating was recorded.
        var lastMoodAt: Date
    }

    /// When this activity was requested. iOS ends a Live Activity after 8 hours,
    /// so the app replaces older ones whenever it can (see `MoodActivityController`).
    var startedAt: Date
}
