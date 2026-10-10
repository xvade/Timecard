import SwiftUI
import TimecardKit
import UniformTypeIdentifiers

/// Root container: two horizontally-paged screens. Page 0 is ``HomeView``;
/// swiping left reveals ``HistoryView`` (page 1), and swiping right returns to
/// Home. Implemented with a page-style `TabView` so the gesture and bounds are
/// the standard system behavior.
struct ContentView: View {
    /// 0 = Home, 1 = History. UI tests start on History to exercise its gestures.
    @State private var page = UITestSupport.isRunning ? 1 : 0

    var body: some View {
        TabView(selection: $page) {
            HomeView().tag(0)
            HistoryView().tag(1)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }
}

/// The home screen (page 0).
///
/// Layout, top to bottom:
/// 1. ``ActiveTimerHeader`` — the running timer's name and live elapsed time.
/// 2. A grid of user-defined timer buttons (empty to start with).
/// 3. A fixed ``StopButton`` that ends the current run (not user-editable).
///
/// The toolbar hosts **Edit** (manage timers) and a **Data** menu (share the
/// runs or locations CSV, back up / restore, Settings).
struct HomeView: View {
    @EnvironmentObject private var store: TimecardStore
    /// Background location recording; drives the locations export and Settings.
    @ObservedObject private var locationTracker = LocationTracker.shared
    /// Foreground/background transitions, used to reset browsing to the root.
    @Environment(\.scenePhase) private var scenePhase

    /// Presents the timer-management sheet.
    @State private var isEditing = false
    /// Presents the Settings sheet.
    @State private var isShowingSettings = false
    /// The staged CSV file to share, if any. Non-nil drives the share sheet.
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
    /// Presents the system file picker for choosing a backup to restore.
    @State private var isImportingBackup = false
    /// A successfully decoded backup awaiting the user's confirmation to apply.
    @State private var pendingRestore: TimecardData?
    /// Message shown when a chosen file can't be read as a backup.
    @State private var restoreError: String?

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
                            Label("Share CSV…", systemImage: "square.and.arrow.up")
                        }
                        // Nothing to share until a run has completed.
                        .disabled(store.entries.isEmpty)

                        Button(action: prepareLocationExport) {
                            Label("Share Locations CSV…", systemImage: "location")
                        }
                        // Nothing to share until a position has been recorded.
                        .disabled(!locationTracker.hasSamples)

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
            .fileImporter(
                isPresented: $isImportingBackup,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false,
                onCompletion: handleBackupSelection
            )
            // Require explicit, destructive confirmation before overwriting data.
            .alert(
                "Restore From Backup?",
                isPresented: restoreConfirmationBinding,
                presenting: pendingRestore
            ) { backup in
                Button("Cancel", role: .cancel) {}
                Button("Replace All Data", role: .destructive) {
                    store.restore(backup)
                }
            } message: { backup in
                Text("""
                This replaces your current \(store.timers.count) timer(s) and \
                \(store.entries.count) run(s) with the backup's \(backup.timers.count) \
                timer(s) and \(backup.entries.count) run(s). This can't be undone.
                """)
            }
            .alert("Couldn't Restore", isPresented: restoreErrorBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(restoreError ?? "")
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

    /// The contents of the folder currently being browsed: subfolders first,
    /// then the timers directly inside it.
    private var folderBrowser: some View {
        let contents = store.contents(ofFolder: browsePath)
        return Group {
            if contents.isEmpty {
                // Can happen if the folder's last timer was just deleted.
                VStack(spacing: 12) {
                    Image(systemName: "folder")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("This folder is empty")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 64)
            } else {
                LazyVGrid(columns: gridColumns, spacing: 12) {
                    ForEach(contents.items) { item in
                        switch item {
                        case .subfolder(let name):
                            let childPath = browsePath + [name]
                            FolderCell(
                                name: name,
                                itemCount: childItemCount(of: childPath),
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
                LazyVGrid(columns: gridColumns, spacing: 12) {
                    ForEach(matches) { timer in
                        timerButton(for: timer, showsFolderPath: true)
                    }
                }
                .padding()
            }
        }
    }

    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 150), spacing: 12)]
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

    /// Number of immediate items in a folder, for the folder cell's subtitle.
    private func childItemCount(of folder: [String]) -> Int {
        store.contents(ofFolder: folder).items.count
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

    /// Forces the automatic backup to refresh immediately, then confirms.
    /// (Backups also happen on their own after every run; this is for peace of
    /// mind before, say, deleting the app or handing off the phone.)
    private func backUpNow() {
        store.backupNow()
        didBackUp = true
    }

    // MARK: Restore

    /// Reads the picked file and, on success, stages it in `pendingRestore` to
    /// trigger the confirmation alert. Nothing is changed until the user
    /// confirms. Decode/read failures surface a friendly error.
    private func handleBackupSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            // Files chosen outside the app's sandbox need security-scoped access.
            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                pendingRestore = try JSONDecoder().decode(TimecardData.self, from: data)
            } catch {
                restoreError = "“\(url.lastPathComponent)” isn't a valid Timecard backup."
            }
        case .failure(let error):
            restoreError = error.localizedDescription
        }
    }

    /// Presents the restore confirmation while a decoded backup is staged.
    private var restoreConfirmationBinding: Binding<Bool> {
        Binding(
            get: { pendingRestore != nil },
            set: { if !$0 { pendingRestore = nil } }
        )
    }

    /// Presents the restore-error alert while a message is set.
    private var restoreErrorBinding: Binding<Bool> {
        Binding(
            get: { restoreError != nil },
            set: { if !$0 { restoreError = nil } }
        )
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

    /// Writes the current entries to a timestamped CSV in the temp directory and
    /// triggers the system share sheet (AirDrop, Messages, Save to Files, …).
    private func prepareExport() {
        let filename = "Timecard-\(Self.fileTimestamp.string(from: Date())).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try CSVExporter.write(entries: store.entries, to: url)
            exportDocument = ExportDocument(url: url)
        } catch {
            // Export is best-effort; the underlying data is untouched on failure.
            // A production app could surface an alert here.
        }
    }

    /// Copies the location log to a timestamped CSV in the temp directory and
    /// triggers the share sheet. Separate from the runs export: a different file
    /// with its own columns (time, longitude, latitude).
    private func prepareLocationExport() {
        let filename = "Timecard-Locations-\(Self.fileTimestamp.string(from: Date())).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try locationTracker.log.exportCopy(to: url)
            exportDocument = ExportDocument(url: url)
        } catch {
            // Best-effort, like the runs export; the log itself is untouched.
        }
    }

    /// Filename-safe timestamp, e.g. `20260605-091500`.
    private static let fileTimestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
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
