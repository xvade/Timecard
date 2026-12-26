import Foundation
import TimecardKit

/// Helpers used only when the app is launched by the UI test bundle (env var
/// `UITEST=1`). They provide deterministic, in-memory data so gesture tests —
/// e.g. history pinch-zoom — are reproducible and don't touch real user data.
enum UITestSupport {
    /// Whether the app was launched by a UI test.
    static var isRunning: Bool {
        ProcessInfo.processInfo.environment["UITEST"] == "1"
    }

    /// Stands in for a data file that can't be read or written.
    struct SimulatedStorageFailure: LocalizedError {
        let errorDescription: String?
    }

    /// The storage the app uses under UI test: in-memory, holding
    /// ``launchSeed()``. `UITEST_STORAGE` can make it misbehave — `unreadable`
    /// fails every load (the app can't read its data), `unwritable` fails every
    /// save — to exercise the screens that report those failures.
    static func launchStorage() -> InMemoryTimecardStorage {
        let storage = InMemoryTimecardStorage(initial: launchSeed())
        switch ProcessInfo.processInfo.environment["UITEST_STORAGE"] {
        case "unreadable":
            storage.loadError = SimulatedStorageFailure(errorDescription: "Simulated: the data file couldn't be read.")
        case "unwritable":
            storage.saveError = SimulatedStorageFailure(errorDescription: "Simulated: the data file couldn't be written.")
        default:
            break
        }
        return storage
    }

    /// Where a log file (moods, focus, meds, misc) lives under UI test: a throwaway
    /// file, or with `UITEST_LOGS=unwritable` a path in a folder that doesn't
    /// exist, so that every write fails.
    static func logURL(_ name: String) -> URL {
        var directory = FileManager.default.temporaryDirectory
        if ProcessInfo.processInfo.environment["UITEST_LOGS"] == "unwritable" {
            directory.appendPathComponent("UITest-missing-\(UUID().uuidString)", isDirectory: true)
        }
        return directory.appendingPathComponent("UITest-\(name)-\(UUID().uuidString).csv")
    }

    /// Stands in for the automatic backup under UI test: none, unless
    /// `UITEST_BACKUP=1`, which gives one holding the default seed (to reach the
    /// "a backup was found" offer together with `UITEST_SEED=empty`).
    static func launchBackup() -> (data: TimecardData, savedAt: Date?)? {
        guard ProcessInfo.processInfo.environment["UITEST_BACKUP"] == "1" else { return nil }
        return (seed(), Date().addingTimeInterval(-3600))
    }

    /// The data the app starts with under UI test. `UITEST_SEED` picks a variant;
    /// unset (or unknown) gives the default ``seed(now:)``.
    static func launchSeed() -> TimecardData {
        switch ProcessInfo.processInfo.environment["UITEST_SEED"] {
        case "crowdedRoot": return crowdedRootSeed()
        case "andTree": return andTreeSeed()
        case "empty": return TimecardData()
        default: return seed()
        }
    }

    /// A tree with an "and" node, for the pick-through flow and the editor:
    /// `School` asks for a class and then an activity; `Projects` is a plain
    /// folder of folders (the shape the editor can turn into an "and" node
    /// keeping its timers); `Lunch` is a plain timer. Nothing has been recorded.
    static func andTreeSeed(now: Date = Date()) -> TimecardData {
        func leaf(_ label: String) -> TimerNode { TimerNode(label: label, kind: .leaf, createdAt: now) }
        func group(_ label: String, _ kind: TimerNode.Kind, _ children: [TimerNode]) -> TimerNode {
            TimerNode(label: label, kind: kind, children: children, createdAt: now)
        }
        let tree = TimerTree(roots: [
            group("School", .and, [
                group("class", .or, [leaf("CSE 312"), leaf("MATH 126")]),
                group("activity", .or, [leaf("lecture"), leaf("homework"), leaf("exam")]),
            ]),
            group("Projects", .or, [
                group("Alpha", .or, [leaf("design"), leaf("build")]),
                group("Beta", .or, [leaf("design")]),
            ]),
            leaf("Lunch"),
        ])
        return TimecardData(
            tree: tree,
            topLevelColors: ["School": .presets[0], "Projects": .presets[1], "Lunch": .presets[2]]
        )
    }

    /// A root crowded enough to scroll, ending in a folder ("Solo") that holds a
    /// single timer ("Only"), for checking that a short folder opened from the
    /// bottom of a scrolled grid shows its contents.
    static func crowdedRootSeed(now: Date = Date()) -> TimecardData {
        var timers = (1...30).map { TimerDefinition(name: String(format: "Timer %02d", $0), createdAt: now) }
        timers.append(TimerDefinition(name: "Solo/Only", createdAt: now))
        return TimecardData(timers: timers)
    }

    /// A fixed set of foldered timers plus a few runs today, anchored to "now"
    /// so the recent blocks are on screen after the initial scroll. Includes a
    /// distinctive two-hour "Focus" run (accessibility id `event-Focus`) that
    /// the pinch test targets and measures.
    static func seed(now: Date = Date()) -> TimecardData {
        let focus = TimerDefinition(name: "Work/Focus", color: .presets[0])
        let email = TimerDefinition(name: "Work/Email", color: .presets[6])
        let reading = TimerDefinition(name: "Personal/Reading", color: .presets[2])
        // An unused timer with no runs — a clean, unambiguous reassign target for
        // the details-popup UI test.
        let errands = TimerDefinition(name: "Personal/Errands", color: .presets[4])
        // A 1-minute run for the zoom-in-to-edit-tiny-runs test.
        let quick = TimerDefinition(name: "Quick", color: .presets[3])
        // A run that straddles a midnight, for the single-block test.
        let overnight = TimerDefinition(name: "Overnight", color: .presets[1])

        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        // The midnight the "Overnight" run straddles: the latest one far enough
        // back that the run (which ends half an hour after it) is over well
        // before "Focus" starts five hours ago. Pinning it to *today's* midnight
        // made it overlap the runs below whenever the tests ran in the small
        // hours, and overlapping runs clamp each other's edits.
        let midnight = Calendar.current.startOfDay(for: ago(390))

        // "Focus" (the block the tests drag) runs 5h–3h ago, then a 1-hour gap
        // before "Email" — so the end handle has room to drag but clamps at
        // Email's start (the neighbor-bound test relies on this).
        let entries = [
            // 23:30 → 00:30 across that midnight: crosses one day boundary.
            TimeEntry(timerID: overnight.id, timerName: overnight.name,
                      startedAt: midnight.addingTimeInterval(-1800), stoppedAt: midnight.addingTimeInterval(1800)),
            TimeEntry(timerID: focus.id, timerName: focus.name, startedAt: ago(300), stoppedAt: ago(180)),
            TimeEntry(timerID: email.id, timerName: email.name, startedAt: ago(120), stoppedAt: ago(90)),
            // 1-minute run, alone in the gap before the active run.
            TimeEntry(timerID: quick.id, timerName: quick.name, startedAt: ago(75), stoppedAt: ago(74)),
        ]
        let active = ActiveRun(timerID: reading.id, timerName: reading.name, startedAt: ago(20))

        return TimecardData(
            timers: [focus, email, reading, errands, quick, overnight],
            entries: entries,
            activeRun: active
        )
    }
}
