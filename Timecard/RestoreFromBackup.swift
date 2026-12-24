import SwiftUI
import TimecardKit
import UniformTypeIdentifiers

/// The "Restore from Backup…" flow: pick a JSON backup, confirm, replace all
/// data. Shared by the Home screen's menu and the screen shown when the app's
/// own data can't be read (``LoadFailureView``).
private struct RestoreFromBackup: ViewModifier {
    @EnvironmentObject private var store: TimecardStore
    /// Presents the system file picker.
    @Binding var isPresented: Bool
    /// A successfully decoded backup awaiting the user's confirmation to apply.
    @State private var pendingRestore: TimecardData?
    /// Message shown when a chosen file can't be used as a backup.
    @State private var restoreError: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $isPresented,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false,
                onCompletion: handleSelection
            )
            // Require explicit, destructive confirmation before replacing data.
            .alert(
                "Restore From Backup?",
                isPresented: Binding(
                    get: { pendingRestore != nil },
                    set: { if !$0 { pendingRestore = nil } }
                ),
                presenting: pendingRestore
            ) { backup in
                Button("Cancel", role: .cancel) {}
                Button("Replace All Data", role: .destructive) {
                    store.restore(backup)
                }
            } message: { backup in
                Text(confirmation(for: backup))
            }
            .alert(
                "Couldn't Restore",
                isPresented: Binding(
                    get: { restoreError != nil },
                    set: { if !$0 { restoreError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(restoreError ?? "")
            }
    }

    /// Reads the picked file and, on success, stages it in `pendingRestore` to
    /// trigger the confirmation alert. Nothing is changed until the user
    /// confirms. Read/decode failures surface an explanation instead.
    private func handleSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            // Files chosen outside the app's sandbox need security-scoped access.
            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
            do {
                pendingRestore = try TimecardData.decodeBackup(from: Data(contentsOf: url))
            } catch let error as TimecardDataError {
                restoreError = "“\(url.lastPathComponent)” can't be restored. \(error.localizedDescription)"
            } catch {
                restoreError = "“\(url.lastPathComponent)” isn't a valid Timecard backup."
            }
        case .failure(let error):
            restoreError = error.localizedDescription
        }
    }

    /// What the confirmation says: what is being swapped for what, and — since
    /// a timer running in the backup resumes from its original start — which
    /// timer that is and since when.
    private func confirmation(for backup: TimecardData) -> String {
        var text: String
        if store.loadError == nil {
            text = "This replaces your current \(store.timers.count) timer(s) and "
                + "\(store.entries.count) run(s) with the backup's \(backup.timers.count) "
                + "timer(s) and \(backup.entries.count) run(s). This can't be undone."
        } else {
            text = "This loads the backup's \(backup.timers.count) timer(s) and "
                + "\(backup.entries.count) run(s). The data file that couldn't be read "
                + "is kept under a new name."
        }
        if let run = backup.activeRun {
            let since = run.startedAt.formatted(date: .abbreviated, time: .shortened)
            text += "\n\n“\(TimerPath(run.timerName).displayName)” was running in this backup "
                + "and will carry on from when it started (\(since))."
        }
        return text
    }
}

extension View {
    /// Attaches the restore-from-backup flow; set `isPresented` to start it.
    func restoreFromBackup(isPresented: Binding<Bool>) -> some View {
        modifier(RestoreFromBackup(isPresented: isPresented))
    }
}
