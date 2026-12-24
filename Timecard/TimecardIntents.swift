import AppIntents
import TimecardKit

// App Intents that expose Timecard to Shortcuts and Siri. They're intentionally
// thin: each one hops to the main actor, drives the shared ``TimecardStore``
// (the same instance the UI uses — see ``AppStore``), and reports back. All of
// the timer rules live in `TimecardKit` where they're unit-tested, so there's
// nothing here worth duplicating a test for.

// MARK: - Timer entity

/// A single timer, surfaced to Shortcuts so the user can pick which one to start
/// (as a parameter, or by name to Siri). Backed by ``TimerDefinition``; carries
/// only the stable id and the name.
struct TimerEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Timer" }
    static var defaultQuery = TimerQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }

    init(_ timer: TimerDefinition) {
        self.init(id: timer.id, name: timer.name)
    }
}

/// Looks timers up for the `Timer` parameter: by id (resolving a saved
/// selection), by typed/spoken text (`EntityStringQuery`), and the full list of
/// suggestions shown in the Shortcuts picker. All read the live store.
struct TimerQuery: EntityQuery, EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [TimerEntity] {
        let wanted = Set(identifiers)
        return (AppStore.loadedForIntent()?.timers ?? []).filter { wanted.contains($0.id) }.map(TimerEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [TimerEntity] {
        (AppStore.loadedForIntent()?.timers(matching: string) ?? []).map(TimerEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [TimerEntity] {
        (AppStore.loadedForIntent()?.timers ?? []).map(TimerEntity.init)
    }
}

// MARK: - Intents

/// Start a chosen timer. Mirrors tapping its button: whatever was running is
/// stopped and recorded first (with the app's usual sub-minute carry-over).
struct StartTimerIntent: AppIntent {
    static var title: LocalizedStringResource { "Start Timer" }
    static var description: IntentDescription {
        IntentDescription("Starts one of your timers, stopping and recording whatever was running.")
    }

    @Parameter(title: "Timer")
    var timer: TimerEntity

    static var parameterSummary: some ParameterSummary { Summary("Start \(\.$timer)") }

    /// Said by every intent while the data file can't be read (typically: the
    /// iPhone hasn't been unlocked since it restarted). Nothing is changed.
    static let unreadableDialog: IntentDialog =
        "Timecard can't read its data right now. Unlock your iPhone and try again."

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let store = AppStore.loadedForIntent() else {
            return .result(dialog: Self.unreadableDialog)
        }
        guard store.timers.contains(where: { $0.id == timer.id }) else {
            return .result(dialog: "That timer no longer exists.")
        }
        store.startTimer(timer.id)
        return .result(dialog: "Started \(timer.name).")
    }
}

/// Stop the running timer and go idle. No-op (with a spoken note) when nothing
/// is running.
struct StopTimerIntent: AppIntent {
    static var title: LocalizedStringResource { "Stop Timer" }
    static var description: IntentDescription {
        IntentDescription("Stops the running timer and records it.")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let store = AppStore.loadedForIntent() else {
            return .result(dialog: StartTimerIntent.unreadableDialog)
        }
        guard let running = store.activeRun else {
            return .result(dialog: "No timer is running.")
        }
        store.stopTimer()
        return .result(dialog: "Stopped \(running.timerName).")
    }
}

/// Report which timer is currently running (for a spoken answer or to chain the
/// name into another shortcut).
struct CurrentTimerIntent: AppIntent {
    static var title: LocalizedStringResource { "Current Timer" }
    static var description: IntentDescription {
        IntentDescription("Tells you which timer is currently running, if any.")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String?> {
        guard let store = AppStore.loadedForIntent() else {
            return .result(value: nil, dialog: StartTimerIntent.unreadableDialog)
        }
        guard let running = store.activeRun else {
            return .result(value: nil, dialog: "Nothing is running.")
        }
        return .result(value: running.timerName, dialog: "\(running.timerName) is running.")
    }
}

// MARK: - App Shortcuts

/// Zero-setup phrases that appear in Shortcuts and are usable with Siri as soon
/// as the app is installed.
struct TimecardShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartTimerIntent(),
            phrases: [
                "Start a timer in \(.applicationName)",
                "Start \(\.$timer) in \(.applicationName)",
            ],
            shortTitle: "Start Timer",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: StopTimerIntent(),
            phrases: [
                "Stop my \(.applicationName) timer",
                "Stop the timer in \(.applicationName)",
            ],
            shortTitle: "Stop Timer",
            systemImageName: "stop.fill"
        )
        AppShortcut(
            intent: CurrentTimerIntent(),
            phrases: [
                "What's running in \(.applicationName)",
                "What am I tracking in \(.applicationName)",
            ],
            shortTitle: "Current Timer",
            systemImageName: "clock"
        )
    }
}
