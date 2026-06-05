import Foundation
import Combine

/// The single source of truth for the app's state and the home for all of its
/// business rules. SwiftUI views observe it via `@StateObject` / `@EnvironmentObject`.
///
/// Responsibilities:
/// - Owns the in-memory ``TimecardData`` and keeps it in sync with disk.
/// - Implements the timer rules: starting one stops the previous run and records
///   it; tapping the already-running timer restarts it; an explicit stop ends
///   the current run and leaves the app idle.
/// - Manages the editable list of timers (add / rename / remove / reorder).
/// - Persists after every mutation, plus a periodic autosave while running.
///
/// The current wall-clock time is injected via `now` so the timing logic is
/// fully deterministic in tests.
public final class TimecardStore: ObservableObject {
    /// The complete application state. Published so views update on any change.
    @Published public private(set) var data: TimecardData

    /// The last error encountered while saving, surfaced for optional UI display.
    /// Saving failures are non-fatal — the in-memory state remains valid.
    @Published public private(set) var lastSaveError: Error?

    private let storage: TimecardStorage
    private let backupWriter: BackupWriter?
    private let now: () -> Date

    /// - Parameters:
    ///   - storage: Where state is loaded from and saved to.
    ///   - backupWriter: Optional out-of-band backup of recorded runs, refreshed
    ///     automatically whenever a run completes. Pass `nil` to disable.
    ///   - now: Clock used for all timestamps; injectable for testing.
    public init(
        storage: TimecardStorage,
        backupWriter: BackupWriter? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.storage = storage
        self.backupWriter = backupWriter
        self.now = now
        // Load whatever was saved previously; fall back to an empty document so a
        // corrupt or missing file never prevents the app from launching.
        do {
            self.data = try storage.load()
        } catch {
            self.data = TimecardData()
            self.lastSaveError = error
        }
    }

    // MARK: Derived state

    /// The user's timers, in display order.
    public var timers: [TimerDefinition] { data.timers }

    /// The run currently in progress, or `nil` when idle.
    public var activeRun: ActiveRun? { data.activeRun }

    /// Completed runs, sorted by start time (newest last).
    public var entries: [TimeEntry] { data.entries }

    /// Whether a timer is currently running.
    public var isRunning: Bool { data.activeRun != nil }

    /// Timers whose name matches `query`, case- and diacritic-insensitively,
    /// preserving display order. An empty or whitespace-only query returns all
    /// timers. Backs the home screen's search field.
    public func timers(matching query: String) -> [TimerDefinition] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return data.timers }
        return data.timers.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    // MARK: Timer control

    /// Starts the timer with `id`.
    ///
    /// If another timer is running it is stopped first and its run recorded.
    /// Tapping the timer that is already running "restarts" it: the in-progress
    /// run is recorded and a brand-new run begins immediately. Unknown ids are
    /// ignored.
    public func startTimer(_ id: UUID, at date: Date? = nil) {
        guard let timer = data.timers.first(where: { $0.id == id }) else { return }
        let timestamp = date ?? now()
        recordActiveRun(stoppedAt: timestamp)
        data.activeRun = ActiveRun(
            timerID: timer.id,
            timerName: timer.name,
            startedAt: timestamp
        )
        persist()
    }

    /// Stops the current timer, recording its run, and leaves the app idle.
    /// Does nothing if no timer is running. Backs the home screen's fixed
    /// "Stop" button.
    public func stopTimer(at date: Date? = nil) {
        guard data.activeRun != nil else { return }
        recordActiveRun(stoppedAt: date ?? now())
        persist()
    }

    /// Moves the active run into `entries` as a completed entry and clears it.
    /// No-op when idle. Caller is responsible for persisting.
    private func recordActiveRun(stoppedAt date: Date) {
        guard let run = data.activeRun else { return }
        // Guard against a stop time before the start (e.g. clock change): never
        // record a negative-length entry.
        let stop = max(date, run.startedAt)
        data.entries.append(run.makeEntry(stoppedAt: stop))
        data.activeRun = nil
    }

    // MARK: Editing timers

    /// Adds a new timer and returns it. Blank names fall back to "Untitled".
    /// When no color is given, one is auto-assigned from the palette so new
    /// timers look distinct.
    @discardableResult
    public func addTimer(name: String, color: TimerColor? = nil) -> TimerDefinition {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let timer = TimerDefinition(
            name: trimmed.isEmpty ? "Untitled" : trimmed,
            color: color ?? TimerColor.preset(forIndex: data.timers.count),
            createdAt: now()
        )
        data.timers.append(timer)
        persist()
        return timer
    }

    /// Replaces the entire state with a restored backup snapshot and persists
    /// it. Used by the in-app restore flow *after* the user confirms, since it
    /// discards all current timers, history, and any running timer.
    public func restore(_ restored: TimecardData) {
        data = restored
        persist()
    }

    /// Changes the color of the timer with `id`. Unknown ids are ignored.
    public func setColor(_ id: UUID, to color: TimerColor) {
        guard let index = data.timers.firstIndex(where: { $0.id == id }) else { return }
        data.timers[index].color = color
        persist()
    }

    /// Renames the timer with `id`. Blank names are ignored. If the renamed timer
    /// is currently running, the active run's name is updated too so the header
    /// reflects the change. Past entries keep the name they were recorded under.
    public func renameTimer(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = data.timers.firstIndex(where: { $0.id == id }) else { return }
        data.timers[index].name = trimmed
        if data.activeRun?.timerID == id {
            data.activeRun?.timerName = trimmed
        }
        persist()
    }

    /// Removes the timer with `id`. If it is currently running, its run is
    /// recorded first so no tracked time is lost. Historical entries are kept.
    public func removeTimer(_ id: UUID, at date: Date? = nil) {
        if data.activeRun?.timerID == id {
            recordActiveRun(stoppedAt: date ?? now())
        }
        data.timers.removeAll { $0.id == id }
        persist()
    }

    /// Reorders timers, matching the semantics of SwiftUI's `onMove(perform:)`.
    /// Implemented in plain Foundation so the kit stays free of any UI framework
    /// dependency.
    public func moveTimers(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { data.timers[$0] }
        // Remove from the highest index down so earlier indices stay valid.
        for index in source.sorted(by: >) {
            data.timers.remove(at: index)
        }
        // `destination` indexes the original array; shift it back by the number
        // of removed elements that sat before it.
        let adjusted = destination - source.filter { $0 < destination }.count
        data.timers.insert(contentsOf: moving, at: adjusted)
        persist()
    }

    // MARK: Export

    /// CSV text for all completed runs, ready to share. See ``CSVExporter``.
    public func exportCSV() -> String {
        CSVExporter.makeCSV(from: data.entries)
    }

    // MARK: Backup

    /// Refreshes the automatic backup with the current full state. Called after
    /// every change (via ``persist()``); also safe to call on launch to ensure
    /// the backup files exist. No-op when no ``BackupWriter`` was provided.
    public func backupNow() {
        runBackup()
    }

    private func runBackup() {
        backupWriter?.backup(data)
    }

    // MARK: Persistence

    /// Saves the current state to disk and refreshes the backup. Called
    /// automatically after every mutation and by the periodic autosave. Failures
    /// are recorded in ``lastSaveError`` rather than thrown, so a transient write
    /// error never crashes the app or loses in-memory state. Backing up here (as
    /// opposed to only on recorded runs) keeps the full setup — names, colors,
    /// order — captured in the backup too.
    public func persist() {
        do {
            try storage.save(data)
            if lastSaveError != nil { lastSaveError = nil }
        } catch {
            lastSaveError = error
        }
        runBackup()
    }

    /// Re-saves the current state. Invoked by the app's 5-minute autosave timer
    /// while a run is in progress, and when the app moves to the background.
    ///
    /// Because the active run's start time is already persisted the instant a
    /// timer starts, this is mostly a low-cost safety net: it writes a small JSON
    /// file at most once every five minutes, which is negligible for battery.
    public func autosave() {
        persist()
    }
}
