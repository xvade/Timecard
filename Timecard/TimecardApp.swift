import SwiftUI
import UIKit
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
                // The data file can be unreadable at launch simply because the
                // device hasn't been unlocked since it restarted (location
                // updates and Shortcuts can start the app that early); retry as
                // soon as protected files become available.
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataDidBecomeAvailableNotification
                )) { _ in
                    if store.loadError != nil { refreshFromDisk() }
                }
        }
        .onChange(of: scenePhase) { previous, phase in
            if phase == .active {
                // Returning to the foreground: read the data if it couldn't be
                // read earlier, and pick up anything an App Intent may have
                // written to disk while this process was suspended.
                refreshFromDisk()
                // Keep the "time since last mood" Lock Screen banner up; iOS
                // only lets the app (re)start it while in the foreground.
                MoodActivityController.refresh()
            } else if previous == .active {
                // Leaving the foreground (backgrounded or about to be
                // suspended/terminated): flush the latest state to disk. (A
                // store that never loaded saves nothing.)
                //
                // Only on the way out. On the way back in, the app passes
                // through `.inactive` before `.active`; saving there would
                // write this process's older state over anything put on disk
                // while it was in the background, just before the reload above
                // could pick it up.
                store.autosave()
            }
        }
    }

    /// Re-reads the data file. If it couldn't be read before and now can, also
    /// refreshes the backups, which the launch-time refresh had to skip.
    private func refreshFromDisk() {
        let wasNotLoaded = store.loadError != nil
        if store.reload(), wasNotLoaded {
            store.backupNow()
        }
    }
}
