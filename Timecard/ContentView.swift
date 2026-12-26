import Combine
import SwiftUI
import TimecardKit

/// Root container: three horizontally-paged screens, Mood ⟷ Home ⟷ History.
/// The app opens on ``HomeView``; swiping right reveals ``MoodView`` and
/// swiping left reveals ``HistoryView``. Implemented with a page-style `TabView`
/// so the gesture and bounds are the standard system behavior.
///
/// Two more screens are pulled over them from Home's header: swiping down on
/// it pulls ``MedView`` down from the top, swiping up on it pulls ``MiscView``
/// up from the bottom, and each is put away with the opposite swipe.
///
/// While the app's data can't be read, none of them is shown: ``LoadFailureView``
/// takes their place, so there is no empty-looking app to start using.
struct ContentView: View {
    private enum Page { case mood, home, history }
    /// A screen pulled over the pager from Home's header.
    private enum PulledPage { case meds, misc }

    @EnvironmentObject private var store: TimecardStore
    @Environment(\.scenePhase) private var scenePhase
    /// UI tests start on History to exercise its gestures.
    @State private var page: Page = UITestSupport.isRunning ? .history : .home
    /// The med or misc page, while one is pulled over the pager.
    @State private var pulledPage: PulledPage?

    var body: some View {
        if let error = store.loadError {
            LoadFailureView(error: error)
        } else {
            ZStack {
                TabView(selection: $page) {
                    MoodView(isCurrentPage: page == .mood).tag(Page.mood)
                    HomeView(
                        onShowMeds: { pulledPage = .meds },
                        onShowMisc: { pulledPage = .misc }
                    )
                    .tag(Page.home)
                    HistoryView().tag(Page.history)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                // Covered by the med or misc page: not there for VoiceOver either.
                .accessibilityHidden(pulledPage != nil)

                switch pulledPage {
                case .meds:
                    MedView(onClose: { pulledPage = nil })
                        .transition(.move(edge: .top))
                        .zIndex(1)
                case .misc:
                    MiscView(onClose: { pulledPage = nil })
                        .transition(.move(edge: .bottom))
                        .zIndex(1)
                case nil:
                    EmptyView()
                }
            }
            .animation(.easeInOut(duration: 0.25), value: pulledPage)
            // Always open to the same screen: whatever page was showing when the
            // app was left, the next pickup starts on Home (which resets itself
            // to its root folder at the same moment).
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    page = .home
                    pulledPage = nil
                }
            }
        }
    }
}

/// Shown on an empty Home when the automatic backup holds data: what it holds,
/// and a button to bring it back.
private struct FoundBackupCard: View {
    let backup: TimecardData
    let savedAt: Date?
    let onRestore: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text("A backup was found")
                .font(.headline)
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Restore This Backup", action: onRestore)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("restore-found-backup")
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        )
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("found-backup")
    }

    private var summary: String {
        var text = "Timecard has no data, but its automatic backup"
        if let savedAt {
            text += " from \(savedAt.formatted(date: .abbreviated, time: .shortened))"
        }
        return text + " holds \(backup.timers.count) timer(s) and \(backup.entries.count) run(s)."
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
    /// Called when the header is swiped down: shows the med page.
    var onShowMeds: () -> Void = {}
    /// Called when the header is swiped up: shows the misc page.
    var onShowMisc: () -> Void = {}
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
    /// Where the grid is (what has been picked, and the page) and the steps
    /// taken to get there, which the back button undoes one at a time.
    @State private var trail = BrowseTrail()
    /// The page of search results showing, while searching.
    @State private var searchPage = 0
    /// Whether the search field has the keyboard.
    @FocusState private var isSearchFocused: Bool

    /// The node whose children the grid is showing: a folder that was opened,
    /// or the choice an "and" node has got to. `nil` at the top of the tree.
    private var browseNode: TimerNode? {
        if case .choosing(_, let parent, _) = store.walk(trail.current.picks) { return parent }
        return nil
    }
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
    /// The newest automatic backup, looked up when the app has no data at all.
    @State private var foundBackup: (data: TimecardData, savedAt: Date?)?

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
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("timer-header")
                    .accessibilityAction(named: "Meds", onShowMeds)
                    .accessibilityAction(named: "Misc", onShowMisc)
                    // Swipe down on the header for the med page, up for the misc
                    // page. Simultaneous, so a sideways swipe that starts here
                    // still turns the page.
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 20).onEnded { value in
                            let vertical = value.translation.height, horizontal = value.translation.width
                            guard abs(vertical) > 40, abs(vertical) > abs(horizontal) else { return }
                            if vertical > 0 { onShowMeds() } else { onShowMisc() }
                        }
                    )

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
                // Edit opens on what you're browsing: this folder, or the choice
                // of an "and" node that is on screen.
                EditTimersView(nodeID: browseNode?.id)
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
                Text("“\(renameFolderConflict ?? "")” can't be used: a timer with the same name already exists there, or it is inside a folder that asks for one pick from each list.")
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
            .task {
                // An app with no data but a backup beside it: the data file has
                // gone missing. Looked up once, and only then.
                if store.tree.isEmpty, store.entries.isEmpty {
                    foundBackup = AppStore.newestBackup()
                }
            }
            // The tree can change under the grid (the editor, a restore, a
            // reload): don't stay somewhere that no longer exists.
            .onChange(of: store.tree) { _, _ in
                settleTrail()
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
        /// A folder, or an "and" node: tapping goes into it.
        case group(TimerNode)
        /// `showsFolderPath` is set in search results, where timers from
        /// different folders are mixed.
        case timer(TimerDefinition, showsFolderPath: Bool)
        /// One option of an "and" node's choice.
        case choice(TimerNode)

        var id: String {
            switch self {
            case .group(let node): return "group:" + node.id.uuidString
            case .timer(let timer, _): return "timer:" + timer.id.uuidString
            case .choice(let node): return "choice:" + node.id.uuidString
            }
        }
    }

    /// What the grid shows: the matches while searching (flat, from every
    /// folder), otherwise what the picks so far lead to — a folder's contents,
    /// or the options of the choice an "and" node has got to — in the tree's
    /// order, leftmost first.
    private var gridItems: [GridItem] {
        if isSearching {
            return store.timers(matching: searchText).map { .timer($0, showsFolderPath: true) }
        }
        guard case .choosing(let options, _, let insideAnd) = store.walk(trail.current.picks) else { return [] }
        let timers = Dictionary(store.timers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return options.compactMap { node in
            if node.isGroup { return .group(node) }
            if insideAnd { return .choice(node) }
            return timers[node.id].map { .timer($0, showsFolderPath: false) }
        }
    }

    /// The labels from the top of the tree down to what the grid is showing.
    private var browseLabels: [String] {
        guard let node = browseNode else { return [] }
        return store.tree.lineage(of: node.id)?.map(\.label) ?? []
    }

    private var grid: some View {
        // Everything on one screen of the grid shares a top-level group, except
        // at the top, where each item is its own.
        let labels = browseLabels
        let runningLeaves = store.activeRun.map { store.leaves(ofTimer: $0.timerID) } ?? []
        return PagedGrid(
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
            case .group(let node):
                FolderCell(
                    name: node.label,
                    folderColor: store.topLevelColor(labels.first ?? node.label),
                    isCompact: true,
                    action: { pick(node) },
                    onRename: { beginRenamingFolder(labels + [node.label]) }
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
            case .choice(let node):
                ChoiceCell(
                    label: node.label,
                    groupColor: store.topLevelColor(labels.first ?? node.label),
                    isPartOfRunningTimer: runningLeaves.contains(node.id),
                    action: { pick(node) }
                )
            }
        } placeholder: {
            if store.tree.isEmpty {
                VStack(spacing: 20) {
                    emptyMessage(
                        symbol: "timer", title: "No timers yet",
                        detail: "Tap **Edit** to add your first timer."
                    )
                    // Nothing at all here, but the automatic backup has
                    // something: the data file has gone missing. Say so.
                    if store.entries.isEmpty, !store.isRunning, let backup = foundBackup {
                        FoundBackupCard(backup: backup.data, savedAt: backup.savedAt) {
                            store.restore(backup.data)
                            foundBackup = nil
                        }
                    }
                }
            } else if isSearching {
                emptyMessage(
                    symbol: "magnifyingglass", title: "No matches",
                    detail: "No timer matches “\(searchText)”."
                )
            } else {
                // A folder made empty on purpose, or a choice with no options yet.
                emptyMessage(symbol: nil, title: "Nothing here yet", detail: "Tap **Edit** to add to it.")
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

    /// Taps a folder, an "and" node or one of its options: goes on to what that
    /// leads to. When it was the last choice of an "and" node, the timer for
    /// that combination starts and the grid returns to where the node was
    /// tapped.
    private func pick(_ node: TimerNode) {
        let picks = trail.current.picks + [node.id]
        switch store.walk(picks) {
        case .choosing:
            trail.open(picks)
        case .complete(let leaves, let andEntryPick):
            guard store.startTimer(forLeaves: leaves) != nil else { return }
            trail.goBack(toPickCount: andEntryPick ?? trail.current.picks.count)
        }
    }

    /// Steps back until the grid is somewhere the tree still has.
    private func settleTrail() {
        let picks = trail.current.picks
        trail.goBack(toPickCount: store.followablePickCount(picks))
        while !trail.current.picks.isEmpty, case .complete = store.walk(trail.current.picks) {
            trail.goBack(toPickCount: trail.current.picks.count - 1)
        }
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

    /// Writes a timestamped folder holding all six CSVs (runs, locations,
    /// moods, focus, meds, misc) to the temp directory and opens the share sheet with
    /// it (AirDrop to a Mac, Save to Files, …).
    private func prepareExport() {
        let name = "Timecard-Export-\(Self.fileTimestamp.string(from: Date()))"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        do {
            try DataExport.writeFolder(
                at: folder,
                entries: store.entries,
                locations: locationTracker.log,
                moods: .shared,
                focus: .shared,
                meds: .shared,
                misc: .shared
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
