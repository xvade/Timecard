import Foundation
import TimecardKit

// Note: not wrapped in `#if DEBUG`. SwiftUI's `#Preview` macros expand and
// compile in every build configuration (including Release), so the helper they
// call must always be available. It's only ever invoked from previews, so it
// adds nothing to the shipping app's behavior.
extension TimecardStore {
    /// Builds a store backed by in-memory storage with sample data, for use in
    /// Xcode previews. Never used in the shipping app.
    ///
    /// - Parameter running: When `true`, a timer is already in progress so the
    ///   header and stop button show their active states.
    static func previewStore(running: Bool = true) -> TimecardStore {
        let work = TimerDefinition(name: "Work", color: .presets[0])
        let email = TimerDefinition(name: "Email", color: .presets[6])
        let workout = TimerDefinition(name: "Workout", color: .presets[4])

        let now = Date()
        let pastEntry = TimeEntry(
            timerID: email.id,
            timerName: "Email",
            startedAt: now.addingTimeInterval(-3600),
            stoppedAt: now.addingTimeInterval(-3000)
        )

        let activeRun = running
            ? ActiveRun(timerID: work.id, timerName: "Work", startedAt: now.addingTimeInterval(-125))
            : nil

        let data = TimecardData(
            timers: [work, email, workout],
            entries: [pastEntry],
            activeRun: activeRun
        )
        return TimecardStore(storage: InMemoryTimecardStorage(initial: data))
    }
}
