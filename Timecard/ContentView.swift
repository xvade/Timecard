import Combine
import SwiftUI
import TimecardKit

/// Root container: three horizontally-paged screens, Mood ⟷ Home ⟷ History.
/// The app opens on ``HomeView``; swiping right reveals ``MoodView`` and
/// swiping left reveals ``HistoryView``. Implemented with a page-style `TabView`
/// so the gesture and bounds are the standard system behavior.
///
/// While the app's data can't be read, none of them is shown: ``LoadFailureView``
/// takes their place, so there is no empty-looking app to start using.
struct ContentView: View {
    private enum Page { case mood, home, history }

    @EnvironmentObject private var store: TimecardStore
    /// UI tests start on History to exercise its gestures.
    @State private var page: Page = UITestSupport.isRunning ? .history : .home

    var body: some View {
        if let error = store.loadError {
            LoadFailureView(error: error)
        } else {
            TabView(selection: $page) {
                MoodView(isCurrentPage: page == .mood).tag(Page.mood)
                HomeView().tag(Page.home)
                HistoryView().tag(Page.history)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }
}

/// The home screen (page 0).
///
/// Layout, top to bottom:
/// 1. ``ActiveTimerHeader`` — the running timer's name and live elapsed time.
/// 2. A grid of user-defined timer buttons (empty to start with).
/// 3. A fixed ``StopButton`` that ends the current run (not user-editable).
///
/// The toolbar hosts **Edit** (manage timers) and a **Data** menu (export the
/// CSVs or the full JSON, back up / restore, Settings).
struct HomeView: View {
    @EnvironmentObject private var store: TimecardStore
    /// Background location recording; its log goes into the export, and Settings.
    private let locationTracker = LocationTracker.shared
    /// Foreground/background transitions, used to reset browsing to the root.
    @Environment(\.scenePhase) private var scenePhase

    /// Presents the timer-management sheet.
    @State private var isEditing = false
    /// Presents the Settings sheet.
    @State private var isShowingSettings = false
    /// The staged export (a folder or a file) to share, if any. Non-nil drives
    /// the share sheet.
    @State private var exportDocument: ExportDocument?
    /// Drives the "backup saved" confirmation after a manual backup.
    @State private var didBackUp = false
    /// Current text in the search field; filters the timer grid by name.
    @State private var searchText = ""
    /// The folder currently being browsed (empty = root). Drilling in appends a
    /// component; the breadcrumb / Back pops it.
    @State private var browsePath: [String] = []
    /// The folder being renamed (its full path), or `nil` when not renaming.
    @State private var renamingFolder: [String]?
    /// Working text for the folder-rename alert.
    @State private var renameFolderText = ""
    /// Set when a folder rename was refused because it would duplicate a path.
    @State private var renameFolderConflict: String?
    /// Starts the restore-from-backup flow (file picker, then confirmation).
    @State private var isImportingBackup = false
    /// A failed manual backup or export to tell the user about.
    @State private var failure: Failure?

    /// Periodic safety-net save. Fires every five minutes; we only write when a
    /// timer is actually running. Writing a small JSON file that rarely is
    /// negligible for battery, and the start of a run is already saved
    /// immediately, so this is just belt-and-suspenders against data loss.
    private let autosaveTimer = Timer.publish(every: 300, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ActiveTimerHeader()
                    .padding(.vertical, 12)

                // Changes that didn't reach the disk or the backups: say so.
                if let problem = SaveProblem(store: store) {
                    SaveWarningBanner(problem: problem) { store.persist() }
                }

                Divider()

                // Breadcrumb only while browsing inside a folder (not searching).
                if isSearching == false && !browsePath.isEmpty {
                    breadcrumbBar
                    Divider()
                }

                ScrollView {
                    if store.timers.isEmpty {
                        emptyState
                    } else if isSearching {
                        searchResults
                    } else {
                        folderBrowser
                    }
                }
                // A new scroll view for each folder (and for search results), so
                // every folder opens at its top. Reusing one scroll view let the
                // previous folder's scroll position carry into the next, which
                // could leave a short folder scrolled out of sight.
                .id(isSearching ? GridPage.search : GridPage.folder(browsePath))

                StopButton()
                    .padding()
            }
            .navigationTitle("Timecard")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search timers"
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Edit") { isEditing = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(action: prepareExport) {
                            Label("Export…", systemImage: "square.and.arrow.up")
                        }

                        Button(action: prepareJSONExport) {
                            Label("Export JSON…", systemImage: "curlybraces")
                        }
                        // Nothing to share from a completely empty app.
                        .disabled(store.timers.isEmpty && store.entries.isEmpty)

                        Button(action: backUpNow) {
                            Label("Back Up Now", systemImage: "externaldrive.fill.badge.timemachine")
                        }
                        // Nothing to back up on a completely empty app.
                        .disabled(store.timers.isEmpty && store.entries.isEmpty)

                        Divider()

                        Button(role: .destructive) {
                            isImportingBackup = true
                        } label: {
                            Label("Restore from Backup…", systemImage: "arrow.down.doc")
                        }

                        Divider()

                        Button {
                            isShowingSettings = true
                        } label: {
                            Label("Settings", systemImage: "gearshape")
                        }
                    } label: {
                        Label("Data", systemImage: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $isEditing) {
                // Edit is scoped to the folder you're browsing: it reorders and
                // pre-seeds new timers into exactly this folder.
                EditTimersView(folder: browsePath)
                    .environmentObject(store)
            }
            .sheet(isPresented: $isShowingSettings) {
                SettingsView(tracker: locationTracker)
            }
            .sheet(item: $exportDocument) { document in
                ShareSheet(items: [document.url])
            }
            .alert("Backup Saved", isPresented: $didBackUp) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your timers and full history were backed up (CSV + JSON).\nFind them in Files › On My iPhone › Timecard.")
            }
            .restoreFromBackup(isPresented: $isImportingBackup)
            .alert(
                failure?.title ?? "",
                isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
                presenting: failure
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { failure in
                Text(failure.message)
            }
            .alert("Rename Folder", isPresented: renameFolderBinding) {
                TextField("Folder name", text: $renameFolderText)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    if let folder = renamingFolder {
                        if store.renameFolder(folder, to: renameFolderText) {
                            // Stay in sync if we're browsing inside the renamed folder.
                            syncBrowsePathAfterRename(folder, to: renameFolderText)
                        } else if !TimerPath(renameFolderText).isEmpty {
                            renameFolderConflict = renameFolderText
                        }
                    }
                }
            } message: {
                Text("Renames the folder and every timer inside it.")
            }
            .alert("Couldn't Rename Folder", isPresented: renameFolderConflictBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("A timer with the same name already exists in “\(renameFolderConflict ?? "")”, so renaming would create a duplicate.")
            }
            .onReceive(autosaveTimer) { _ in
                if store.isRunning { store.autosave() }
            }
            // Always return to the home screen (root folder) on the next pickup.
            // Resetting when the app enters the background covers being
            // unfocused/app-switched away and the phone being locked, while
            // leaving transient interruptions (Control Center, an incoming call —
            // which only make the scene `.inactive`) untouched.
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    browsePath = []
                }
            }
        }
    }

    // MARK: Subviews

    /// Shown before the user has created any timers.
    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "timer")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("No timers yet")
                .font(.headline)
            Text("Tap **Edit** to add your first timer.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 64)
    }

    /// Whether the user is currently searching (non-empty query).
    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Folder browsing

    /// Tappable path showing the current folder, with a Back control. Each
    /// component jumps to that ancestor folder.
    private var breadcrumbBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    if !browsePath.isEmpty { browsePath.removeLast() }
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.medium))
                }

                Divider().frame(height: 16)

                Button("Home") { browsePath.removeAll() }
                    .font(.subheadline)
                ForEach(Array(browsePath.enumerated()), id: \.offset) { index, component in
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Button(component) {
                        // Jump to this ancestor by trimming deeper components.
                        browsePath = Array(browsePath.prefix(index + 1))
                    }
                    .font(.subheadline)
                    .foregroundStyle(index == browsePath.count - 1 ? Color.primary : Color.accentColor)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    /// The contents of the folder currently being browsed: its subfolders and
    /// the timers directly inside it, interleaved in their stored order.
    private var folderBrowser: some View {
        let contents = store.contents(ofFolder: browsePath)
        return Group {
            if contents.isEmpty {
                // Can happen if the folder's last timer was just deleted.
                Text("This folder is empty")
                    .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.top, 64)
            } else {
                AdaptiveGrid {
                    ForEach(contents.items) { item in
                        switch item {
                        case .subfolder(let name):
                            let childPath = browsePath + [name]
                            FolderCell(
                                name: name,
                                folderColor: store.color(forPath: childPath.joined(separator: "/")),
                                action: { browsePath = childPath },
                                onRename: { beginRenamingFolder(childPath) }
                            )
                        case .timer(let timer):
                            timerButton(for: timer)
                        }
                    }
                }
                .padding()
            }
        }
    }

    /// Flat, global search results (full folder paths shown for disambiguation).
    private var searchResults: some View {
        let matches = store.timers(matching: searchText)
        return Group {
            if matches.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("No matches")
                        .font(.headline)
                    Text("No timer matches “\(searchText)”.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 64)
                .padding(.horizontal)
            } else {
                AdaptiveGrid {
                    ForEach(matches) { timer in
                        timerButton(for: timer, showsFolderPath: true)
                    }
                }
                .padding()
            }
        }
    }

    /// A timer button wired to start its timer on tap.
    private func timerButton(for timer: TimerDefinition, showsFolderPath: Bool = false) -> some View {
        TimerButton(
            timer: timer,
            isActive: store.activeRun?.timerID == timer.id,
            timerColor: store.color(for: timer),
            showsFolderPath: showsFolderPath
        ) {
            store.startTimer(timer.id)
        }
    }

    /// Opens the rename-folder alert seeded with the folder's current name.
    private func beginRenamingFolder(_ folder: [String]) {
        renamingFolder = folder
        renameFolderText = folder.last ?? ""
    }

    /// Keeps `browsePath` valid if the folder we're inside (or an ancestor) was
    /// renamed, so the breadcrumb doesn't point at a now-nonexistent folder.
    private func syncBrowsePathAfterRename(_ folder: [String], to newName: String) {
        let newLeaf = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newLeaf.isEmpty, browsePath.count >= folder.count,
              Array(browsePath.prefix(folder.count)) == folder else { return }
        var updated = browsePath
        updated[folder.count - 1] = newLeaf
        browsePath = updated
    }

    // MARK: Export

    /// Forces the automatic backup to refresh immediately, then says whether it
    /// was written. (Backups also happen on their own after every change; this
    /// is for peace of mind before, say, deleting the app or handing off the
    /// phone — so it must not claim success when the write failed.)
    private func backUpNow() {
        if store.backupNow() {
            didBackUp = true
        } else {
            failure = Failure(
                title: "Backup Failed",
                message: store.lastBackupError?.localizedDescription ?? "The backup could not be written."
            )
        }
    }

    /// Presents the duplicate-name error after a refused folder rename.
    private var renameFolderConflictBinding: Binding<Bool> {
        Binding(
            get: { renameFolderConflict != nil },
            set: { if !$0 { renameFolderConflict = nil } }
        )
    }

    /// Presents the folder-rename alert while a folder is staged for renaming.
    private var renameFolderBinding: Binding<Bool> {
        Binding(
            get: { renamingFolder != nil },
            set: { if !$0 { renamingFolder = nil } }
        )
    }

    /// Writes the complete timecard state (timers, colors, order, runs, the
    /// running timer: the same document as the JSON backup) to a timestamped
    /// file in the temp directory and opens the share sheet with it.
    private func prepareJSONExport() {
        let filename = "Timecard-\(Self.fileTimestamp.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try store.exportJSON().write(to: url, options: .atomic)
            exportDocument = ExportDocument(url: url)
        } catch {
            failure = Failure(title: "Export Failed", message: error.localizedDescription)
        }
    }

    /// Writes a timestamped folder holding all three CSVs (runs, locations,
    /// moods) to the temp directory and opens the share sheet with it (AirDrop
    /// to a Mac, Save to Files, …).
    private func prepareExport() {
        let name = "Timecard-Export-\(Self.fileTimestamp.string(from: Date()))"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        do {
            try DataExport.writeFolder(
                at: folder,
                entries: store.entries,
                locations: locationTracker.log,
                moods: .shared
            )
            exportDocument = ExportDocument(url: folder)
        } catch {
            // The underlying data is untouched; just say the export didn't happen.
            failure = Failure(title: "Export Failed", message: error.localizedDescription)
        }
    }

    /// Filename-safe timestamp, e.g. `20260605-091500`.
    private static let fileTimestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
}

/// A failed user-initiated action (manual backup, export) to report in an alert.
private struct Failure {
    let title: String
    let message: String
}

/// Changes that exist only in memory, or backups that have fallen behind.
private struct SaveProblem {
    let title: String
    let detail: String

    /// The store's current save or backup failure, if any; an unsaved change
    /// is the more serious, so it wins.
    init?(store: TimecardStore) {
        if let error = store.lastSaveError {
            title = "Changes aren't being saved"
            detail = error.localizedDescription
        } else if let error = store.lastBackupError {
            title = "Backups aren't being written"
            detail = error.localizedDescription
        } else {
            return nil
        }
    }
}

/// A band under the header warning that saving or backing up is failing, with
/// the reason and a way to try again. It stays until a save succeeds.
private struct SaveWarningBanner: View {
    let problem: SaveProblem
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(problem.title)
                    .font(.subheadline.weight(.semibold))
                Text(problem.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            Spacer(minLength: 8)
            Button("Retry", action: onRetry)
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.15))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("save-warning")
    }
}

/// What the home grid is showing, used as the scroll view's identity so each
/// folder (and the search results) gets a scroll view of its own.
private enum GridPage: Hashable {
    case folder([String])
    case search
}

/// Identifiable wrapper so a freshly generated export file can drive a
/// `.sheet(item:)` presentation.
private struct ExportDocument: Identifiable {
    let id = UUID()
    let url: URL
}

#Preview("Home") {
    HomeView()
        .environmentObject(TimecardStore.previewStore())
}

#Preview("Root (paged)") {
    ContentView()
        .environmentObject(TimecardStore.previewStore())
}
