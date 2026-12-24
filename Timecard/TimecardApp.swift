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
        // UI tests launch with deterministic, in-memory data (no disk, no
        // backups) so gesture tests like history pinch-zoom are reproducible.
        if UITestSupport.isRunning {
            _store = StateObject(wrappedValue: TimecardStore(storage: UITestSupport.launchStorage()))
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
                // The data file can be unreadable at launch simply because the
                // device hasn't been unlocked since it restarted; retry as soon
                // as protected files become available.
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataDidBecomeAvailableNotification
                )) { _ in
                    retryLoadIfNeeded()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                retryLoadIfNeeded()
            } else {
                // Persist whenever we leave the foreground (backgrounded or about
                // to be suspended/terminated) so the latest state is always on
                // disk. (A store that never loaded saves nothing.)
                store.autosave()
            }
        }
    }

    /// If the data couldn't be read earlier, tries again; on success also
    /// refreshes the backups, which the launch-time refresh had to skip.
    private func retryLoadIfNeeded() {
        guard store.loadError != nil else { return }
        if store.reload() {
            store.backupNow()
        }
    }
}
