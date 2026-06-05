import SwiftUI
import TimecardKit

/// The home screen.
///
/// Layout, top to bottom:
/// 1. ``ActiveTimerHeader`` — the running timer's name and live elapsed time.
/// 2. A grid of user-defined timer buttons (empty to start with).
/// 3. A fixed ``StopButton`` that ends the current run (not user-editable).
///
/// The toolbar hosts **Edit** (manage timers) and **Export** (share a CSV).
struct ContentView: View {
    @EnvironmentObject private var store: TimecardStore

    /// Presents the timer-management sheet.
    @State private var isEditing = false
    /// The staged CSV file to share, if any. Non-nil drives the share sheet.
    @State private var exportDocument: ExportDocument?
    /// Drives the "backup saved" confirmation after a manual backup.
    @State private var didBackUp = false
    /// Current text in the search field; filters the timer grid by name.
    @State private var searchText = ""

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

                ScrollView {
                    if store.timers.isEmpty {
                        emptyState
                    } else {
                        let matches = store.timers(matching: searchText)
                        if matches.isEmpty {
                            noMatchesState
                        } else {
                            timerGrid(matches)
                        }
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
                        Button(action: backUpNow) {
                            Label("Back Up Now", systemImage: "externaldrive.fill.badge.timemachine")
                        }
                    } label: {
                        Label("Data", systemImage: "square.and.arrow.up")
                    }
                    // Nothing to export or back up until a run has completed.
                    .disabled(store.entries.isEmpty)
                }
            }
            .sheet(isPresented: $isEditing) {
                EditTimersView()
                    .environmentObject(store)
            }
            .sheet(item: $exportDocument) { document in
                ShareSheet(items: [document.url])
            }
            .alert("Backup Saved", isPresented: $didBackUp) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your timers and full history were backed up (CSV + JSON).\nFind them in Files › On My iPhone › Timecard.")
            }
            .onReceive(autosaveTimer) { _ in
                if store.isRunning { store.autosave() }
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

    /// Shown when a search matches none of the existing timers.
    private var noMatchesState: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("No matches")
                .font(.headline)
            Text("No timer is named “\(searchText)”.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 64)
        .padding(.horizontal)
    }

    /// The grid of tappable timer buttons for the given (possibly filtered) list.
    private func timerGrid(_ timers: [TimerDefinition]) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
            spacing: 12
        ) {
            ForEach(timers) { timer in
                TimerButton(
                    timer: timer,
                    isActive: store.activeRun?.timerID == timer.id
                ) {
                    store.startTimer(timer.id)
                }
            }
        }
        .padding()
    }

    // MARK: Export

    /// Forces the automatic backup to refresh immediately, then confirms.
    /// (Backups also happen on their own after every run; this is for peace of
    /// mind before, say, deleting the app or handing off the phone.)
    private func backUpNow() {
        store.backupNow()
        didBackUp = true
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

#Preview {
    ContentView()
        .environmentObject(TimecardStore.previewStore())
}
