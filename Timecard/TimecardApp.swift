import SwiftUI
import TimecardKit

/// App entry point.
///
/// Owns the single ``TimecardStore`` and injects it into the view hierarchy.
/// The store loads any previously saved data on creation, so an in-progress
/// timer resumes automatically when the app is relaunched.
@main
struct TimecardApp: App {
    /// One store for the whole app. State persists to `timecard.json` in
    /// Documents, and every change is auto-backed-up — to `Timecard-Backup.csv`
    /// (run history) and `Timecard-Backup.json` (the full, restorable setup:
    /// timers, colors, order, history) — in the same Files-app-visible directory.
    @StateObject private var store: TimecardStore

    /// Tracks foreground/background transitions so we can flush state to disk.
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // One store for the app and its App Intents alike (see ``AppStore``), so
        // a timer started from Shortcuts and one started in the UI act on the
        // same in-memory state.
        _store = StateObject(wrappedValue: AppStore.shared)
        // Resume background location tracking on every launch, including a
        // background relaunch triggered by significant-change monitoring.
        LocationTracker.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                // Refresh the backup file on launch so it always exists and is
                // up to date, even if it was removed or this is a new install
                // restoring data.
                .task { store.backupNow() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // Returning to the foreground: pick up anything an App Intent
                // may have written to disk while this process was suspended.
                store.reload()
                // Keep the "time since last mood" Lock Screen banner up; iOS
                // only lets the app (re)start it while in the foreground.
                MoodActivityController.refresh()
            } else {
                // Leaving the foreground (backgrounded or about to be
                // suspended/terminated): flush the latest state to disk.
                store.autosave()
            }
        }
    }
}
