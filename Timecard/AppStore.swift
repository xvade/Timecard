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

    private static func make() -> TimecardStore {
        // UI tests launch with deterministic, in-memory data (no disk, no
        // backups) so gesture tests like history pinch-zoom stay reproducible.
        if UITestSupport.isRunning {
            return TimecardStore(storage: InMemoryTimecardStorage(initial: UITestSupport.seed()))
        }
        return TimecardStore(
            storage: FileTimecardStorage.documentsStore(),
            backupWriter: CompositeBackupWriter([
                CSVFileBackupWriter.documentsBackup(),
                JSONFileBackupWriter.documentsBackup(),
            ])
        )
    }
}
