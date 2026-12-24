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
        // UI tests launch with deterministic, in-memory data (no disk, no
        // backups) so gesture tests like history pinch-zoom are reproducible.
        if UITestSupport.isRunning {
            _store = StateObject(wrappedValue: TimecardStore(
                storage: InMemoryTimecardStorage(initial: UITestSupport.launchSeed())
            ))
        } else {
            _store = StateObject(wrappedValue: TimecardStore(
                storage: FileTimecardStorage.documentsStore(),
                backupWriter: CompositeBackupWriter([
                    CSVFileBackupWriter.documentsBackup(),
                    JSONFileBackupWriter.documentsBackup(),
                ])
            ))
        }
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
            // Persist whenever we leave the foreground (backgrounded or about to
            // be suspended/terminated) so the latest state is always on disk.
            if phase != .active {
                store.autosave()
            }
        }
    }
}
