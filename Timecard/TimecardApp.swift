import SwiftUI
import TimecardKit

/// App entry point.
///
/// Owns the single ``TimecardStore`` and injects it into the view hierarchy.
/// The store loads any previously saved data on creation, so an in-progress
/// timer resumes automatically when the app is relaunched.
@main
struct TimecardApp: App {
    /// One store for the whole app, persisting to `timecard.json` in Documents.
    @StateObject private var store = TimecardStore(storage: FileTimecardStorage.documentsStore())

    /// Tracks foreground/background transitions so we can flush state to disk.
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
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
