import ActivityKit
import Foundation
import TimecardKit

/// Keeps the "time since last mood" Live Activity on the Lock Screen.
///
/// iOS limits a Live Activity to 8 hours (after which it lingers, ended, for up
/// to 4 more) and only lets an app start one while it is in the foreground. So
/// the app starts a fresh activity on every mood rating, and on each return to
/// the foreground replaces one that is more than an hour old. Used at least
/// every few hours, the banner never lapses.
enum MoodActivityController {
    /// Replace an activity older than this on foregrounding, to reset its 8-hour clock.
    static let refreshAge: TimeInterval = 60 * 60

    /// A rating was just recorded: restart the banner counting from `time`.
    static func moodRecorded(at time: Date) {
        restart(since: time)
    }

    /// The app came to the foreground: make sure a current banner is showing.
    static func refresh() {
        guard let last = MoodLog.shared.lastEntry()?.time else { return }
        let showing = Activity<MoodActivityAttributes>.activities.first { $0.activityState == .active }
        if let showing,
           showing.content.state.lastMoodAt == last,
           Date().timeIntervalSince(showing.attributes.startedAt) < refreshAge {
            return
        }
        restart(since: last)
    }

    private static func restart(since time: Date) {
        guard !UITestSupport.isRunning,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let previous = Activity<MoodActivityAttributes>.activities
        do {
            // Start the new one before ending the old, so the banner never blinks out.
            _ = try Activity.request(
                attributes: MoodActivityAttributes(startedAt: Date()),
                content: ActivityContent(state: .init(lastMoodAt: time), staleDate: nil),
                pushType: nil
            )
        } catch {
            // Not allowed right now (e.g. backgrounded); the next foreground retries.
            return
        }
        Task {
            for activity in previous {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
