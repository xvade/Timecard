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
    @Environment(\.scenePhase) private var scenePhase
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
            // Always open to the same screen: whatever page was showing when the
            // app was left, the next pickup starts on Home (which resets itself
            // to its root folder at the same moment).
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { page = .home }
            }
        }
    }
}

/// The home screen (the middle page).
///
/// Layout, top to bottom:
/// 1. The top bar: **Edit** (manage timers), the search field in the middle,
///    and the **Data** menu (export the CSVs or the full JSON, back up /
///    restore, Settings).
/// 2. ``ActiveTimerHeader`` — the running timer's path and live elapsed time.
/// 3. ``PagedGrid`` — the timers and folders of the folder being browsed,
///    three to a row. It doesn't scroll: what doesn't fit is on further pages,
///    and its bottom row is always back / home / more.
///
/// There is no stop button: a timer runs until another is started.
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
    /// Where the grid is (folder and page) and the steps taken to get there,
    /// which the back button undoes one at a time.
    @State private var trail = BrowseTrail()
    /// The page of search results showing, while searching.
    @State private var searchPage = 0
    /// Whether the search field has the keyboard.
    @FocusState private var isSearchFocused: Bool

    /// The folder currently being browsed (empty = root).
    private var browsePath: [String] { trail.current.folder }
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
                    .padding(.vertical, 6)

                // Changes that didn't reach the disk or the backups: say so.
                if let problem = SaveProblem(store: store) {
                    SaveWarningBanner(problem: problem) { store.persist() }
                }

                Divider()

                grid
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .navigationTitle("Timecard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Edit") { isEditing = true }
                }
                // Search sits where the title was.
                ToolbarItem(placement: .principal) {
                    searchField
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
                        // (Only a folder shown in the grid can be renamed, so the
                        // folder being browsed never changes its own path here.)
                        if !store.renameFolder(folder, to: renameFolderText),
                           !TimerPath(renameFolderText).isEmpty {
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
                    trail.goHome()
                    searchText = ""
                    isSearchFocused = false
                }
            }
            .onChange(of: searchText) { _, _ in
                searchPage = 0
            }
        }
    }

    // MARK: Subviews

    /// The search field in the middle of the top bar.
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search timers", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isSearchFocused)
                .accessibilityIdentifier("search-field")
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color(.secondarySystemBackground)))
        .frame(width: 230)
    }

    /// Whether the user is currently searching (non-empty query).
    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: The grid

    /// One button in the grid.
    private enum GridItem: Identifiable {
        case folder(name: String, path: [String])
        /// `showsFolderPath` is set in search results, where timers from
        /// different folders are mixed.
        case timer(TimerDefinition, showsFolderPath: Bool)

        var id: String {
            switch self {
            case .folder(_, let path): return "folder:" + path.joined(separator: "/")
            case .timer(let timer, _): return "timer:" + timer.id.uuidString
            }
        }
    }

    /// What the grid shows: the matches while searching (flat, from every
    /// folder), otherwise the folder being browsed — its subfolders and the
    /// timers directly inside it, interleaved in their stored order.
    private var gridItems: [GridItem] {
        if isSearching {
            return store.timers(matching: searchText).map { .timer($0, showsFolderPath: true) }
        }
        return store.contents(ofFolder: browsePath).items.map { item in
            switch item {
            case .subfolder(let name): return .folder(name: name, path: browsePath + [name])
            case .timer(let timer): return .timer(timer, showsFolderPath: false)
            }
        }
    }

    private var grid: some View {
        PagedGrid(
            items: gridItems,
            page: isSearching ? searchPage : trail.current.page,
            canGoBack: isSearching || trail.canGoBack,
            canGoHome: isSearching || !trail.isAtHome,
            onBack: goBack,
            onHome: {
                searchText = ""
                trail.goHome()
            },
            onMore: showMore
        ) { item in
            switch item {
            case .folder(let name, let path):
                FolderCell(
                    name: name,
                    folderColor: store.color(forPath: path.joined(separator: "/")),
                    isCompact: true,
                    action: { trail.open(path) },
                    onRename: { beginRenamingFolder(path) }
                )
            case .timer(let timer, let showsFolderPath):
                TimerButton(
                    timer: timer,
                    isActive: store.activeRun?.timerID == timer.id,
                    timerColor: store.color(for: timer),
                    showsFolderPath: showsFolderPath,
                    isCompact: true
                ) {
                    store.startTimer(timer.id)
                }
            }
        } placeholder: {
            if store.timers.isEmpty {
                emptyMessage(
                    symbol: "timer", title: "No timers yet",
                    detail: "Tap **Edit** to add your first timer."
                )
            } else if isSearching {
                emptyMessage(
                    symbol: "magnifyingglass", title: "No matches",
                    detail: "No timer matches “\(searchText)”."
                )
            } else {
                // Can happen if the folder's last timer was just deleted.
                emptyMessage(symbol: nil, title: "This folder is empty", detail: nil)
            }
        }
    }

    private func emptyMessage(symbol: String?, title: String, detail: LocalizedStringKey?) -> some View {
        VStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.headline)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal)
    }

    /// Back undoes the last step. While searching that is the last page turn of
    /// the results, or else the search itself.
    private func goBack() {
        if isSearching {
            if searchPage > 0 {
                searchPage -= 1
            } else {
                searchText = ""
            }
        } else {
            trail.goBack()
        }
    }

    /// More shows the next page, wrapping to the first after the last.
    private func showMore(pageCount: Int) {
        if isSearching {
            searchPage = (min(searchPage, pageCount - 1) + 1) % pageCount
        } else {
            trail.showMore(pageCount: pageCount)
        }
    }

    /// Opens the rename-folder alert seeded with the folder's current name.
    private func beginRenamingFolder(_ folder: [String]) {
        renamingFolder = folder
        renameFolderText = folder.last ?? ""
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
