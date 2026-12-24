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
/// - Never saves over stored data it failed to read (see ``loadError``).
///
/// The current wall-clock time is injected via `now` so the timing logic is
/// fully deterministic in tests.
public final class TimecardStore: ObservableObject {
    /// The complete application state. Published so views update on any change.
    @Published public private(set) var data: TimecardData

    /// Why the stored data could not be read, or `nil` once it has been.
    ///
    /// While this is set the store is *not loaded*: ``data`` is an empty
    /// placeholder, and nothing is saved or backed up — writing that placeholder
    /// out would destroy the real data the moment it became readable again
    /// (a locked device, a damaged file, a file from a newer version). The app
    /// shows the failure instead of its normal screens. The way out is
    /// ``reload()`` succeeding, or the user choosing ``restore(_:)`` or
    /// ``startEmpty()``, both of which set the unreadable data aside first.
    @Published public private(set) var loadError: Error?

    /// The error from the most recent save, or `nil` if it succeeded. A failed
    /// save is non-fatal — the in-memory state remains valid and the next save
    /// retries — but the app shows it, since until one succeeds the changes
    /// exist only in memory.
    @Published public private(set) var lastSaveError: Error?

    /// The error from the most recent backup, or `nil` if it succeeded.
    @Published public private(set) var lastBackupError: Error?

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
        // Load whatever was saved previously. A missing file is simply an empty
        // document; a file that can't be read leaves the store not loaded (see
        // `loadError`) rather than pretending there was nothing there.
        do {
            self.data = try storage.load()
        } catch {
            self.data = TimecardData()
            self.loadError = error
        }
        // Bridge older files (per-timer colors) into the top-level group colors.
        if loadError == nil { migrateGroupColorsIfNeeded() }
    }

    // MARK: Recovering from a failed load

    /// Re-reads the stored data, returning whether the store is loaded
    /// afterwards.
    ///
    /// - After a failed load (``loadError``), this is the retry: worth calling
    ///   whenever the cause may have passed. The app does so each time it
    ///   becomes active and when the device is unlocked.
    /// - On a loaded store it picks up anything written to storage behind this
    ///   store's back (an App Intent running in another process). Every change
    ///   is saved as it is made, so storage is normally identical to memory and
    ///   nothing happens. Two cases keep what is in memory instead: a save that
    ///   failed (``lastSaveError``), because memory then holds changes storage
    ///   doesn't; and a re-read that fails, because the state already loaded is
    ///   still good. The second is reported through ``lastSaveError`` too, and
    ///   the next successful save clears it.
    @discardableResult
    public func reload() -> Bool {
        if loadError == nil, lastSaveError != nil { return true }
        let loaded: TimecardData
        do {
            loaded = try storage.load()
        } catch {
            if loadError != nil {
                loadError = error
                return false
            }
            lastSaveError = error
            return true
        }
        let wasNotLoaded = loadError != nil
        if wasNotLoaded { loadError = nil }
        // Don't republish an unchanged document: every view would redraw.
        if wasNotLoaded || loaded != data {
            data = loaded
            migrateGroupColorsIfNeeded()
        }
        return true
    }

    /// Gives up on stored data that can't be read and starts with an empty
    /// document. The unreadable data is set aside, not deleted. Does nothing
    /// when the store is loaded.
    public func startEmpty() {
        guard loadError != nil else { return }
        replaceData(with: TimecardData())
    }

    /// Makes `newData` the whole state and saves it. If the stored data could
    /// not be read, it is first set aside so this save doesn't destroy it; if
    /// even that fails, nothing changes and the failure is left in place.
    private func replaceData(with newData: TimecardData) {
        if loadError != nil {
            do {
                try storage.setAsideStoredData()
            } catch {
                loadError = error
                return
            }
            loadError = nil
        }
        data = newData
        migrateGroupColorsIfNeeded(alwaysPersist: true)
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

    /// Timers whose full path matches `query`, case- and diacritic-insensitively,
    /// preserving display order. Matching the whole path means a folder name
    /// ("meetings") or a leaf ("standup") both find `Work/Meetings/Standup`. An
    /// empty or whitespace-only query returns all timers. Backs the home screen's
    /// global search field.
    public func timers(matching query: String) -> [TimerDefinition] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return data.timers }
        return data.timers.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    /// The immediate contents of the folder at `folderPath` (use `[]` for the
    /// root): its direct subfolders and the timers sitting directly inside it,
    /// interleaved into a single ordered `items` list (plus `subfolders` /
    /// `timers` split out for counts and search). Powers the home screen's
    /// drill-down browser and the folder-scoped Edit screen.
    ///
    /// Ordering is by first appearance in the stored timer list — a subfolder
    /// appears at its earliest contained timer — but is then freely rearrangeable
    /// via ``moveItems(inFolder:fromOffsets:toOffset:)``, so a folder is a
    /// first-class item rather than always trailing its earliest leaf.
    public func contents(ofFolder folderPath: [String]) -> FolderContents {
        let folder = TimerPath(components: folderPath).components
        var subfolders: [String] = []
        var timersHere: [TimerDefinition] = []
        var items: [FolderItem] = []
        var seenFolders = Set<String>()
        for timer in data.timers {
            let comps = timer.path.components
            // Skip anything not under this folder.
            guard comps.count > folder.count,
                  Array(comps.prefix(folder.count)) == folder else { continue }
            if comps.count == folder.count + 1 {
                timersHere.append(timer)            // a timer directly in this folder
                items.append(.timer(timer))
            } else {
                let child = comps[folder.count]     // an immediate subfolder
                if seenFolders.insert(child).inserted {
                    subfolders.append(child)
                    items.append(.subfolder(child))
                }
            }
        }
        return FolderContents(subfolders: subfolders, timers: timersHere, items: items)
    }

    // MARK: Timer control

    /// Starts the timer with `id`.
    ///
    /// If another timer is running it is stopped first and its run recorded.
    /// Tapping the timer that is already running "restarts" it: the in-progress
    /// run is recorded and a brand-new run begins immediately. Unknown ids are
    /// ignored.
    ///
    /// A run too short to record on its own (under ``minimumRecordedDuration``)
    /// isn't discarded when another timer is started right after it: its elapsed
    /// time rolls into the new run, which inherits the short run's start time. (On
    /// a plain ``stopTimer(at:)`` there's nothing to carry into, so the short run
    /// is still dropped.)
    public func startTimer(_ id: UUID, at date: Date? = nil) {
        guard let timer = data.timers.first(where: { $0.id == id }) else { return }
        let timestamp = date ?? now()
        let carriedStart = carryOverStart(before: timestamp)
        recordActiveRun(stoppedAt: timestamp)
        data.activeRun = ActiveRun(
            timerID: timer.id,
            timerName: timer.name,
            startedAt: carriedStart ?? timestamp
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

    /// Runs shorter than this when they finish are treated as accidental taps and
    /// discarded rather than recorded.
    public static let minimumRecordedDuration: TimeInterval = 60

    /// Moves the active run into `entries` as a completed entry and clears it.
    /// A run under ``minimumRecordedDuration`` (e.g. a fat-fingered double tap) is
    /// dropped instead of recorded. No-op when idle. Caller persists.
    private func recordActiveRun(stoppedAt date: Date) {
        guard let run = data.activeRun else { return }
        // Guard against a stop time before the start (e.g. clock change): never
        // record a negative-length entry.
        let stop = max(date, run.startedAt)
        if stop.timeIntervalSince(run.startedAt) >= Self.minimumRecordedDuration {
            data.entries.append(run.makeEntry(stoppedAt: stop))
        }
        data.activeRun = nil
    }

    /// The start time the next run should inherit from the run being stopped, or
    /// nil when there's nothing to carry over. A run under
    /// ``minimumRecordedDuration`` is never recorded on its own; rather than lose
    /// that time when the user immediately starts another timer, the new run
    /// absorbs it by adopting the short run's start. Mirrors the duration test in
    /// ``recordActiveRun(stoppedAt:)`` so the two agree on the boundary.
    private func carryOverStart(before date: Date) -> Date? {
        guard let run = data.activeRun else { return nil }
        let stop = max(date, run.startedAt)
        guard stop.timeIntervalSince(run.startedAt) < Self.minimumRecordedDuration else { return nil }
        return run.startedAt
    }

    // MARK: Editing timers

    /// Adds a new timer and returns it. The name may be a folder path
    /// (`"Work/Meetings/Standup"`); it is normalized before storing. Blank names
    /// fall back to "Untitled".
    ///
    /// Color is a property of the timer's *top-level group* (its first path
    /// component), not the individual timer: a timer added into an existing group
    /// inherits that group's color, and one that starts a new group is assigned a
    /// distinct palette color (or `color`, if given, which sets the group's color).
    ///
    /// The returned timer carries a fresh, stable ``TimerDefinition/id`` that is
    /// preserved across later renames and folder moves.
    ///
    /// Paths are unique: if a timer already exists at this path, nothing is added
    /// (or recolored) and that existing timer is returned instead.
    @discardableResult
    public func addTimer(name: String, color: TimerColor? = nil) -> TimerDefinition {
        let path = TimerPath(name)
        let resolvedName = path.isEmpty ? "Untitled" : path.rawValue
        if let existing = data.timers.first(where: { $0.path.rawValue == resolvedName }) {
            return existing
        }
        let timer = TimerDefinition(name: resolvedName, createdAt: now())
        data.timers.append(timer)
        if let color {
            data.topLevelColors[timer.topLevelKey] = color
        } else if data.topLevelColors[timer.topLevelKey] == nil {
            data.topLevelColors[timer.topLevelKey] = TimerColor.preset(forIndex: data.topLevelColors.count)
        }
        persist()
        return timer
    }

    /// Whether a timer other than `excluding` already exists at `name`'s path.
    /// Paths are compared after normalization and are case-sensitive, so
    /// `Work/Standup` and `Personal/Standup` are distinct.
    public func timerExists(atPath name: String, excluding id: UUID? = nil) -> Bool {
        let path = TimerPath(name)
        guard !path.isEmpty else { return false }
        return data.timers.contains { $0.id != id && $0.path.rawValue == path.rawValue }
    }

    /// Whether `name`'s path is an existing folder, i.e. some timer's path
    /// strictly extends it (`Work` is a folder when `Work/Email` exists).
    public func folderExists(atPath name: String) -> Bool {
        let folder = TimerPath(name).components
        guard !folder.isEmpty else { return false }
        return data.timers.contains {
            let comps = $0.path.components
            return comps.count > folder.count && Array(comps.prefix(folder.count)) == folder
        }
    }

    /// Whether a new timer may be added at `name`: it must be non-blank, not
    /// another timer's path, and not an existing folder's. The last rule is what
    /// keeps a folder-prefilled add field (`"Work/"`, which normalizes to
    /// `Work`) from creating a stray `Work` timer beside the `Work` folder.
    public func canAddTimer(named name: String) -> Bool {
        !TimerPath(name).isEmpty && !timerExists(atPath: name) && !folderExists(atPath: name)
    }

    /// Replaces the entire state with a restored backup snapshot and persists
    /// it. Used by the in-app restore flow *after* the user confirms, since it
    /// discards all current timers, history, and any running timer. A backup
    /// predating top-level group colors is migrated on the way in. Also the way
    /// out of a failed load (``loadError``): the unreadable data is set aside.
    ///
    /// A timer that was running when the backup was made resumes from its
    /// original start, however long ago that was.
    public func restore(_ restored: TimecardData) {
        replaceData(with: restored)
    }

    // MARK: Colors (per top-level group)

    /// The color of a top-level group (a top-level folder name or a root timer's
    /// name), falling back to the default if none is set.
    public func topLevelColor(_ key: String) -> TimerColor {
        data.topLevelColors[key] ?? .default
    }

    /// The display color for `timer`: the color of its top-level group, so all
    /// timers in a folder share one color.
    public func color(for timer: TimerDefinition) -> TimerColor {
        data.topLevelColors[timer.topLevelKey] ?? timer.color
    }

    /// The display color for a run recorded under `name` (a full path string),
    /// resolved by its top-level component. Used by history for runs whose timer
    /// may since have been deleted.
    public func color(forPath name: String) -> TimerColor {
        let key = TimerPath(name).components.first ?? name
        return data.topLevelColors[key] ?? .default
    }

    /// Sets the color of a top-level group — recoloring every timer in that
    /// top-level folder (or the single root timer of that name) at once.
    public func setTopLevelColor(_ key: String, to color: TimerColor) {
        guard !key.isEmpty else { return }
        data.topLevelColors[key] = color
        persist()
    }

    /// Assigns a distinct palette color to any current top-level group that has
    /// none yet (e.g. a rename just created a new group). Does not persist.
    private func ensureGroupColors() {
        for timer in data.timers where data.topLevelColors[timer.topLevelKey] == nil {
            data.topLevelColors[timer.topLevelKey] = TimerColor.preset(forIndex: data.topLevelColors.count)
        }
    }

    /// Bridges files saved before colors became a top-level-group property: each
    /// group without a color adopts its first member's old per-timer color (so
    /// existing setups keep a sensible look), and any remaining gaps fall to the
    /// palette. Persists only if it changed something, unless `alwaysPersist`.
    private func migrateGroupColorsIfNeeded(alwaysPersist: Bool = false) {
        var changed = false
        for timer in data.timers where data.topLevelColors[timer.topLevelKey] == nil {
            data.topLevelColors[timer.topLevelKey] = timer.color
            changed = true
        }
        if changed || alwaysPersist { persist() }
    }

    /// Renames (and/or moves) the timer with `id`. The new name may be a folder
    /// path (`"Work/Meetings/Standup"`), which also moves the timer between
    /// folders; it is normalized before storing. Blank names are ignored, and the
    /// timer's stable `id` is unchanged. If the timer is currently running, the
    /// active run's name is updated too so the header reflects the change. Past
    /// entries keep the name they were recorded under.
    ///
    /// Paths are unique: a rename onto another timer's path is ignored. Returns
    /// whether the timer now has the requested name.
    @discardableResult
    public func renameTimer(_ id: UUID, to name: String) -> Bool {
        let path = TimerPath(name)
        guard !path.isEmpty, !timerExists(atPath: name, excluding: id),
              let index = data.timers.firstIndex(where: { $0.id == id }) else { return false }
        let oldKey = data.timers[index].topLevelKey
        let wasRootOwned = data.timers[index].path.components.count == 1
        data.timers[index].name = path.rawValue
        if data.activeRun?.timerID == id {
            data.activeRun?.timerName = path.rawValue
        }
        // Keep the color sensible as the timer changes group: moving into an
        // existing group inherits its color; a root timer that owned its color
        // keeps it across a rename; any other new group gets a fresh palette color.
        let newKey = data.timers[index].topLevelKey
        if newKey != oldKey, data.topLevelColors[newKey] == nil {
            if wasRootOwned, let owned = data.topLevelColors[oldKey] {
                data.topLevelColors[newKey] = owned
            } else {
                data.topLevelColors[newKey] = TimerColor.preset(forIndex: data.topLevelColors.count)
            }
        }
        persist()
        return true
    }

    /// Renames a folder, re-pathing every timer inside it (and its subfolders)
    /// while preserving each timer's stable `id`. For example renaming the folder
    /// `["Work", "Meetings"]` to "Syncs" turns `Work/Meetings/Standup` into
    /// `Work/Syncs/Standup`.
    ///
    /// `newName` may itself contain `/` to move the folder deeper. Blank names,
    /// an empty `folderPath`, or a folder that matches nothing are ignored.
    ///
    /// Paths are unique: if any re-pathed timer would land on the path of a timer
    /// outside the folder (e.g. merging into an existing folder with a same-named
    /// timer), nothing is renamed. Returns whether the rename happened.
    @discardableResult
    public func renameFolder(_ folderPath: [String], to newName: String) -> Bool {
        let oldFolder = TimerPath(components: folderPath).components
        let newLeaf = TimerPath(newName)
        guard !oldFolder.isEmpty, !newLeaf.isEmpty else { return false }
        let newFolder = Array(oldFolder.dropLast()) + newLeaf.components

        // The new path for each timer inside the folder (strictly extending it).
        var rebased: [Int: String] = [:]
        for index in data.timers.indices {
            let comps = data.timers[index].path.components
            guard comps.count > oldFolder.count,
                  Array(comps.prefix(oldFolder.count)) == oldFolder else { continue }
            rebased[index] = (newFolder + comps.dropFirst(oldFolder.count))
                .joined(separator: TimerPath.separator)
        }
        let staying = Set(data.timers.indices.filter { rebased[$0] == nil }
            .map { data.timers[$0].path.rawValue })
        guard !rebased.values.contains(where: staying.contains) else { return false }

        for (index, path) in rebased {
            data.timers[index].name = path
            if data.activeRun?.timerID == data.timers[index].id {
                data.activeRun?.timerName = path
            }
        }
        let changed = !rebased.isEmpty
        if changed {
            // Renaming a *top-level* folder carries its shared color to the new
            // name (deeper renames don't change the top-level color key).
            if oldFolder.count == 1, let newTop = newFolder.first, newTop != oldFolder[0],
               let color = data.topLevelColors[oldFolder[0]], data.topLevelColors[newTop] == nil {
                data.topLevelColors[newTop] = color
            }
            ensureGroupColors()
            persist()
        }
        return changed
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

    /// Reorders the immediate children of `folder` (use `[]` for the root) —
    /// subfolders and direct timers, as the one interleaved list returned by
    /// ``contents(ofFolder:)``. `source`/`destination` index that `items` list,
    /// matching SwiftUI's `onMove(fromOffsets:toOffset:)`, so the folder-scoped
    /// Edit screen can wire straight to it.
    ///
    /// Folders are first-class here: a subfolder moves as a whole block, so its
    /// position is independent of where its earliest timer happens to sit.
    /// Reordering inside one folder never disturbs another folder's contents or
    /// the folder's own place within its parent — it only permutes the array
    /// slots already occupied by this folder's timers, needing no contiguity
    /// assumption. Reimplemented in plain Foundation to keep the kit UI-free.
    public func moveItems(inFolder folder: [String], fromOffsets source: IndexSet, toOffset destination: Int) {
        let f = TimerPath(components: folder).components

        // The array slots holding timers under this folder, in array order.
        let slots = data.timers.indices.filter { i in
            let comps = data.timers[i].path.components
            return comps.count > f.count && Array(comps.prefix(f.count)) == f
        }
        guard !slots.isEmpty else { return }

        // Group those timers by immediate child (a direct timer is its own group;
        // a deeper timer joins its subfolder's group), preserving appearance
        // order. `keys` is therefore the current `items` order shown in the UI.
        var keys: [String] = []
        var groups: [String: [TimerDefinition]] = [:]
        for i in slots {
            let comps = data.timers[i].path.components
            let key = comps.count == f.count + 1
                ? "timer:" + data.timers[i].id.uuidString
                : "folder:" + comps[f.count]
            if groups[key] == nil { keys.append(key) }
            groups[key, default: []].append(data.timers[i])
        }

        // Apply the move to the item (key) order, mirroring `moveTimers`.
        guard source.allSatisfy({ $0 >= 0 && $0 < keys.count }),
              destination >= 0, destination <= keys.count else { return }
        let moving = source.map { keys[$0] }
        var newKeys = keys
        for index in source.sorted(by: >) { newKeys.remove(at: index) }
        let adjusted = destination - source.filter { $0 < destination }.count
        newKeys.insert(contentsOf: moving, at: adjusted)
        guard newKeys != keys else { return }

        // Rebuild the region in the new order (each group keeps its internal
        // order) and write it back into the same slots, lowest first.
        let rebuilt = newKeys.flatMap { groups[$0] ?? [] }
        for (slot, timer) in zip(slots, rebuilt) {
            data.timers[slot] = timer
        }
        persist()
    }

    // MARK: Editing recorded runs

    /// Adjusts the start/stop times of the completed entry with `id` (e.g. from
    /// dragging it on the history timeline). The two times are ordered and held
    /// at least `minimumDuration` apart, so an edit can never invert or collapse a
    /// run. Unknown ids are ignored.
    public func updateEntry(
        _ id: UUID,
        startedAt: Date,
        stoppedAt: Date,
        minimumDuration: TimeInterval = 60
    ) {
        guard let index = data.entries.firstIndex(where: { $0.id == id }) else { return }
        let start = min(startedAt, stoppedAt)
        let stop = max(startedAt, stoppedAt, start.addingTimeInterval(minimumDuration))
        guard data.entries[index].startedAt != start || data.entries[index].stoppedAt != stop else { return }
        data.entries[index].startedAt = start
        data.entries[index].stoppedAt = stop
        persist()
    }

    /// Deletes the recorded entry with `id`. Unknown ids are ignored.
    public func deleteEntry(_ id: UUID) {
        guard data.entries.contains(where: { $0.id == id }) else { return }
        data.entries.removeAll { $0.id == id }
        persist()
    }

    /// Reassigns the entry with `id` to a different timer, snapshotting that
    /// timer's current name onto the run (so exports/history reflect the new
    /// timer). Unknown entry or timer ids are ignored.
    public func reassignEntry(_ id: UUID, toTimer timerID: UUID) {
        guard let index = data.entries.firstIndex(where: { $0.id == id }),
              let timer = data.timers.first(where: { $0.id == timerID }) else { return }
        data.entries[index].timerID = timer.id
        data.entries[index].timerName = timer.name
        persist()
    }

    /// The limits within which the entry with `id` may be resized without
    /// overlapping its neighbors. `lower` is the end of the run immediately
    /// before it (a start dragged earlier should clamp here); `upper` is the
    /// start of the run immediately after it — including the live run, which
    /// starts after every completed entry — (an end dragged later should clamp
    /// here). `nil` means there is no neighbor on that side. Because only one
    /// timer runs at a time, these are the touching edges between adjacent runs,
    /// so clamping to them reads as "the timer was switched at that moment."
    public func neighborBounds(forEntry id: UUID, now: Date = Date()) -> (lower: Date?, upper: Date?) {
        guard let entry = data.entries.first(where: { $0.id == id }) else { return (nil, nil) }
        var lower: Date?
        var upper: Date?
        for other in data.entries where other.id != id {
            if other.startedAt < entry.startedAt {
                // Immediately-preceding run = the latest-ending one before us.
                if lower == nil || other.stoppedAt > lower! { lower = other.stoppedAt }
            } else if other.startedAt > entry.startedAt {
                // Immediately-following run = the earliest-starting one after us.
                if upper == nil || other.startedAt < upper! { upper = other.startedAt }
            }
        }
        if let run = data.activeRun, run.startedAt > entry.startedAt {
            if upper == nil || run.startedAt < upper! { upper = run.startedAt }
        }
        return (lower, upper)
    }

    // MARK: Editing the running run

    /// The limits within which the live run's start may be dragged: `lower` is the
    /// end of the run immediately before it (start can't be pulled earlier than
    /// that), and there is never an `upper` neighbor — its end is always "now".
    /// Mirrors ``neighborBounds(forEntry:now:)`` for the in-progress run, which
    /// isn't a recorded entry.
    public func neighborBoundsForActiveRun() -> (lower: Date?, upper: Date?) {
        guard let run = data.activeRun else { return (nil, nil) }
        let lower = data.entries
            .filter { $0.startedAt < run.startedAt }
            .map { $0.stoppedAt }
            .max()
        return (lower, nil)
    }

    /// Adjusts the start time of the in-progress run (e.g. by dragging its start
    /// handle on the timeline). Only the start moves — the end is always "now" —
    /// and it is clamped so it can't precede the previous run's end or come within
    /// `minimumDuration` of `now`. No-op when idle.
    public func updateActiveRunStart(
        _ startedAt: Date,
        now: Date = Date(),
        minimumDuration: TimeInterval = 60
    ) {
        guard let run = data.activeRun else { return }
        var start = startedAt
        if let lower = neighborBoundsForActiveRun().lower { start = max(start, lower) }
        start = min(start, now.addingTimeInterval(-minimumDuration))
        guard start != run.startedAt else { return }
        data.activeRun?.startedAt = start
        persist()
    }

    /// Reassigns the in-progress run to a different timer, keeping its start. The
    /// header updates to the new timer immediately. Unknown timer ids and the idle
    /// state are ignored.
    public func reassignActiveRun(toTimer timerID: UUID) {
        guard data.activeRun != nil,
              let timer = data.timers.first(where: { $0.id == timerID }) else { return }
        data.activeRun?.timerID = timer.id
        data.activeRun?.timerName = timer.name
        persist()
    }

    /// Stops the running timer and discards its in-progress run *without*
    /// recording it — the "delete the currently-running entry" action from history
    /// editing. Unlike ``stopTimer(at:)`` (which records the run), this throws the
    /// run away entirely and leaves the app idle. No-op when idle.
    public func discardActiveRun() {
        guard data.activeRun != nil else { return }
        data.activeRun = nil
        persist()
    }

    // MARK: Filling gaps

    /// A blank span on the timeline that a new run can fill, plus the timer to
    /// assign it to: the run immediately after the gap (or the active run), else
    /// the run immediately before it.
    public struct GapFill: Equatable {
        public let start: Date
        public let end: Date
        public let timerID: UUID
        public let timerName: String
    }

    /// If `time` falls in a *bounded* blank gap, returns the gap to fill and a
    /// suggested timer: the next run's (a completed run or the active run), or,
    /// when the gap runs up to `now` with nothing after it, the previous run's. A gap is fillable only when it has a
    /// run on the earlier side (so it isn't the open-ended past) and a run / the
    /// active run / `now` on the later side, and `time` is not in the future or
    /// inside an existing run. Otherwise returns `nil`.
    public func gapFill(at time: Date, now: Date = Date()) -> GapFill? {
        guard time < now else { return nil }                                  // future
        if data.entries.contains(where: { $0.startedAt <= time && time < $0.stoppedAt }) { return nil } // inside a run
        if let run = data.activeRun, run.startedAt <= time { return nil }     // inside the active run

        // Earlier bound: the run that ends nearest before `time`. None ⇒ the
        // open-ended past, which isn't fillable.
        guard let prev = data.entries
            .filter({ $0.stoppedAt <= time })
            .max(by: { $0.stoppedAt < $1.stoppedAt }) else { return nil }
        let lo = prev.stoppedAt

        // Later bound: the nearest run starting at/after `time` (completed or
        // active), else `now`. That run, if any, supplies the timer.
        var hi = now
        var timer = (id: prev.timerID, name: prev.timerName)
        if let next = data.entries
            .filter({ $0.startedAt >= time })
            .min(by: { $0.startedAt < $1.startedAt }),
           next.startedAt < hi {
            hi = next.startedAt
            timer = (next.timerID, next.timerName)
        }
        if let run = data.activeRun, run.startedAt >= time, run.startedAt < hi {
            hi = run.startedAt
            timer = (run.timerID, run.timerName)
        }

        guard hi > lo else { return nil }
        return GapFill(start: lo, end: hi, timerID: timer.id, timerName: timer.name)
    }

    /// Creates a run filling the bounded blank gap at `time` (see
    /// ``gapFill(at:now:)``), assigned to its suggested timer, and returns
    /// its id so the caller can open it for editing — or `nil` if `time` isn't in
    /// a fillable gap.
    @discardableResult
    public func createGapFillEntry(at time: Date, now: Date = Date()) -> UUID? {
        guard let gap = gapFill(at: time, now: now) else { return nil }
        let entry = TimeEntry(
            timerID: gap.timerID, timerName: gap.timerName,
            startedAt: gap.start, stoppedAt: gap.end
        )
        data.entries.append(entry)
        persist()
        return entry.id
    }

    // MARK: Export

    /// CSV text for all completed runs, ready to share. See ``CSVExporter``.
    public func exportCSV() -> String {
        CSVExporter.makeCSV(from: data.entries)
    }

    /// The complete state as JSON, ready to share: timers with their colors and
    /// order, every run, and the running timer. The same document as the
    /// automatic JSON backup, so "Restore from Backup…" reads it back.
    public func exportJSON() throws -> Data {
        try data.encodedJSON()
    }

    // MARK: Backup

    /// Refreshes the automatic backup with the current full state, returning
    /// whether it was written (the failure, if any, is in ``lastBackupError``).
    /// Backups also happen after every change (via ``persist()``); this is for
    /// launch, so the files always exist, and for the manual "Back Up Now".
    /// Does nothing and returns `false` while the store is not loaded; returns
    /// `true` when no ``BackupWriter`` was provided.
    @discardableResult
    public func backupNow() -> Bool {
        guard loadError == nil else { return false }
        runBackup()
        return lastBackupError == nil
    }

    private func runBackup() {
        do {
            try backupWriter?.backup(data)
            if lastBackupError != nil { lastBackupError = nil }
        } catch {
            lastBackupError = error
        }
    }

    // MARK: Persistence

    /// Saves the current state to disk and refreshes the backup. Called
    /// automatically after every mutation and by the periodic autosave. Failures
    /// are recorded in ``lastSaveError`` rather than thrown, so a transient write
    /// error never crashes the app or loses in-memory state. Backing up here (as
    /// opposed to only on recorded runs) keeps the full setup — names, colors,
    /// order — captured in the backup too.
    ///
    /// Does nothing while the store is not loaded (``loadError``): the state in
    /// memory is then a placeholder, and the data on disk must be left alone.
    public func persist() {
        guard loadError == nil else { return }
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
