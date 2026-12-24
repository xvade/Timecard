import Foundation
import TimecardKit

/// The single ``TimecardStore`` shared by the SwiftUI app and its App Intents.
///
/// App Shortcuts defined in the app run in the app's own process — the system
/// launches the app in the background to service them when it isn't already
/// running — so routing both the UI (`TimecardApp`) and the intents
/// (`TimecardIntents`) through one instance keeps their in-memory state
/// coherent. As a backstop for any change that lands on disk while a *separate*
/// app process was suspended, the app reloads from disk when it returns to the
/// foreground (see ``TimecardApp`` and ``TimecardStore/reload()``).
///
/// The instance is created lazily and exactly once, the first time either the
/// app or an intent touches it. `static let` gives that thread-safe, run-once
/// initialization for free.
enum AppStore {
    static let shared: TimecardStore = make()

    /// The shared store for an App Intent to act on, or `nil` while the data
    /// can't be read. An intent can start the app in the background before the
    /// device has been unlocked since it restarted, when the data file is still
    /// encrypted; this tries the read again first, so an intent that runs after
    /// the unlock works without the app having been opened.
    @MainActor
    static func loadedForIntent() -> TimecardStore? {
        shared.loadError == nil || shared.reload() ? shared : nil
    }

    /// The automatic JSON backup (the mirror and its dated copies).
    private static let jsonBackup = JSONFileBackupWriter.documentsBackup()

    /// The newest automatic backup with something in it, for offering a restore
    /// when the app has no data at all (its data file is gone but the backups
    /// beside it are not). `nil` when there is none.
    static func newestBackup() -> (data: TimecardData, savedAt: Date?)? {
        if UITestSupport.isRunning { return UITestSupport.launchBackup() }
        return jsonBackup.newestBackup()
    }

    private static func make() -> TimecardStore {
        // UI tests launch with deterministic, in-memory data (no disk, no
        // backups) so gesture tests like history pinch-zoom stay reproducible.
        if UITestSupport.isRunning {
            return TimecardStore(storage: UITestSupport.launchStorage())
        }
        let store = TimecardStore(
            storage: FileTimecardStorage.documentsStore(),
            backupWriter: CompositeBackupWriter([
                CSVFileBackupWriter.documentsBackup(),
                jsonBackup,
            ])
        )
        // Starting with nothing while the backup holds something means the data
        // file went missing. The first change made now (a Shortcut starting a
        // timer, say) would overwrite that backup, so set a copy of it aside
        // first. Home offers to restore it (see ``newestBackup()``).
        if store.loadError == nil, store.timers.isEmpty, store.entries.isEmpty, !store.isRunning {
            _ = try? jsonBackup.keepCopyOfMirror()
        }
        return store
    }
}
