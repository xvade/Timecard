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
            self.data = Self.normalized(try storage.load())
        } catch {
            self.data = TimecardData()
            self.loadError = error
        }
        // Bridge older files (per-timer colors) into the top-level group colors.
        if loadError == nil {
            // The copy of an older file must be taken before anything saves.
            upgradeSchemaIfNeeded()
            migrateGroupColorsIfNeeded()
        }
    }

    /// A file from an older schema version was just read: it has already been
    /// converted in memory (see ``TimecardData``), so keep an untouched copy of
    /// the file as it was and save it in the current shape.
    private func upgradeSchemaIfNeeded() {
        guard loadError == nil, data.schemaVersion < TimecardData.currentSchemaVersion else { return }
        do {
            try storage.keepCopyOfStoredData(tag: "v\(data.schemaVersion)")
        } catch {
            // The conversion loses nothing (the flat timer list is still
            // written), so it goes ahead; say that the copy wasn't kept.
            lastBackupError = error
        }
        data.schemaVersion = TimecardData.currentSchemaVersion
        persist()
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
            loaded = Self.normalized(try storage.load())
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
            upgradeSchemaIfNeeded()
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
        data = Self.normalized(newData)
        // A restored file is the user's own copy of the older shape; it is
        // simply saved in the current one.
        data.schemaVersion = TimecardData.currentSchemaVersion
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
    /// as one ordered `items` list (plus `subfolders` / `timers` split out for
    /// counts and search), in the order the tree stores them. The path-based
    /// view of the tree: what ``moveItems(inFolder:fromOffsets:toOffset:)`` indexes. (The app's
    /// grids use ``browseItems(at:)`` instead.)
    ///
    /// A "folder" here is any group in the tree, found by its labels. An "and"
    /// node has no browsable contents in this sense — its children are choices,
    /// not timers — so it lists the timers made through it so far, and the
    /// groups inside it list nothing.
    public func contents(ofFolder folderPath: [String]) -> FolderContents {
        let labels = TimerPath(components: folderPath).components
        let empty = FolderContents(subfolders: [], timers: [], items: [])
        var children = data.tree.roots
        if !labels.isEmpty {
            guard let group = data.tree.group(atLabels: labels),
                  let lineage = data.tree.lineage(of: group.id) else { return empty }
            if lineage.dropLast().contains(where: { $0.kind == .and }) { return empty }
            if group.kind == .and {
                let made = data.timers.filter {
                    let comps = $0.path.components
                    return comps.count > labels.count && Array(comps.prefix(labels.count)) == labels
                }
                return FolderContents(subfolders: [], timers: made, items: made.map { .timer($0) })
            }
            children = group.children
        }
        let byID = Dictionary(data.timers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var subfolders: [String] = []
        var timersHere: [TimerDefinition] = []
        var items: [FolderItem] = []
        for child in children {
            if child.isGroup {
                subfolders.append(child.label)
                items.append(.subfolder(child.label))
            } else if let timer = byID[child.id] {
                timersHere.append(timer)
                items.append(.timer(timer))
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
            insertEntry(run.makeEntry(stoppedAt: stop))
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
    /// (`"Work/Meetings/Standup"`); it is normalized, and "or" groups are created
    /// for any folders on the way that don't exist yet. Blank names fall back to
    /// "Untitled".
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
    ///
    /// Nothing can be added by path inside an "and" node (see
    /// ``pathRunsThroughAndNode(_:)``; check ``canAddTimer(named:)`` first): the
    /// timer returned then is not stored.
    @discardableResult
    public func addTimer(name: String, color: TimerColor? = nil) -> TimerDefinition {
        let path = TimerPath(name)
        let labels = path.isEmpty ? ["Untitled"] : path.components
        let resolvedName = labels.joined(separator: TimerPath.separator)
        if let existing = data.timers.first(where: { $0.name == resolvedName }) {
            return existing
        }
        guard !pathRunsThroughAndNode(resolvedName) else {
            return TimerDefinition(name: resolvedName, createdAt: now())
        }
        let leaf = TimerNode(label: labels[labels.count - 1], kind: .leaf, createdAt: now())
        var tree = data.tree
        tree.insertLeaf(leaf, inGroupAt: Array(labels.dropLast()), groupDate: leaf.createdAt)
        data.tree = tree
        let timer = data.timers.first { $0.id == leaf.id }
            ?? TimerDefinition(id: leaf.id, name: resolvedName, createdAt: leaf.createdAt)
        if let color {
            data.topLevelColors[timer.topLevelKey] = color
        } else if data.topLevelColors[timer.topLevelKey] == nil {
            data.topLevelColors[timer.topLevelKey] = nextGroupColor()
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

    /// Whether `name`'s path is an existing folder: a group in the tree reached
    /// by those labels (`Work` is a folder when `Work/Email` exists).
    public func folderExists(atPath name: String) -> Bool {
        let folder = TimerPath(name).components
        guard !folder.isEmpty else { return false }
        return data.tree.group(atLabels: folder) != nil
    }

    /// Whether `name`'s path passes through an "and" node. Nothing can be added
    /// or moved there by path: what sits under an "and" node are its lists and
    /// their options, and one more of either changes what a complete pick is
    /// for every timer already made through it. They are edited as nodes
    /// (``addNode(label:kind:under:)``) instead.
    public func pathRunsThroughAndNode(_ name: String) -> Bool {
        var labels = TimerPath(name).components
        while !labels.isEmpty {
            if let group = data.tree.group(atLabels: labels),
               data.tree.lineage(of: group.id)?.contains(where: { $0.kind == .and }) == true {
                return true
            }
            labels.removeLast()
        }
        return false
    }

    /// Whether a new timer may be added at `name`: it must be non-blank, not
    /// another timer's path, not an existing folder's, and not inside an "and"
    /// node. The folder rule is what keeps a folder-prefilled add field
    /// (`"Work/"`, which normalizes to `Work`) from creating a stray `Work` timer
    /// beside the `Work` folder.
    public func canAddTimer(named name: String) -> Bool {
        !TimerPath(name).isEmpty && !timerExists(atPath: name) && !folderExists(atPath: name)
            && !pathRunsThroughAndNode(name)
    }

    /// Replaces the entire state with a restored backup snapshot and persists
    /// it. Used by the in-app restore flow *after* the user confirms, since it
    /// discards all current timers, history, and any running timer. A backup
    /// predating top-level group colors is migrated on the way in. Also the way
    /// out of a failed load (``loadError``): the unreadable data is set aside.
    ///
    /// A timer that was running when the backup was made resumes from its
    /// original start, however long ago that was.
    ///
    /// What is being replaced is kept: a copy of the stored data as it was just
    /// before the restore is left beside it (`…-before-restore-<date>-<time>`),
    /// so a restore of the wrong file can be undone by restoring that copy.
    public func restore(_ restored: TimecardData) {
        if loadError == nil, !data.isEmpty {
            do {
                try storage.keepCopyOfStoredData(tag: "before-restore")
            } catch {
                // The user has confirmed the restore; it goes ahead, and the
                // missing copy is reported like any other backup failure.
                lastBackupError = error
            }
        }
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

    /// A palette color for a new top-level group: the first one no *current*
    /// group has, so new groups stay distinct; once every palette color is in
    /// use, the palette is gone round again. (Colors are also remembered for
    /// names no longer in use, so that old runs in History keep their color;
    /// those don't count here.)
    private func nextGroupColor() -> TimerColor {
        let inUse = data.tree.roots.compactMap { data.topLevelColors[$0.label] }
        let taken = Set(inUse)
        return TimerColor.presets.first { !taken.contains($0) } ?? TimerColor.preset(forIndex: inUse.count)
    }

    /// Assigns a distinct palette color to any current top-level group that has
    /// none yet (e.g. a rename just created a new group). Does not persist.
    private func ensureGroupColors() {
        let keys = data.tree.roots.map(\.label) + data.timers.map(\.topLevelKey)
        for key in keys where data.topLevelColors[key] == nil {
            data.topLevelColors[key] = nextGroupColor()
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
        // The per-timer colors have now done all they are for. They are not
        // written to the file, so drop them here too: memory then matches what
        // a re-read of the file gives.
        if data.tree.hasNodeColors { data.tree.clearColors() }
        if changed || alwaysPersist { persist() }
    }

    /// Renames (and/or moves) the timer with `id`. The new name may be a folder
    /// path (`"Work/Meetings/Standup"`), which also moves the timer between
    /// folders; it is normalized before storing. Blank names are ignored, and the
    /// timer's stable `id` is unchanged. If the timer is currently running, the
    /// active run's name is updated too so the header reflects the change. Past
    /// entries keep the name they were recorded under.
    ///
    /// A new name in the same folder only changes the leaf's label, so the timer
    /// keeps its place. A new folder moves the leaf to the end of that folder
    /// (creating it if needed); a folder left empty by the move disappears.
    ///
    /// Paths are unique: a rename onto another timer's path is ignored, and so
    /// is one onto the path of a folder (no `Work` timer beside a `Work`
    /// folder, as for a new timer) unless the move itself empties that folder.
    /// Only a plain timer can be renamed this way; one made through an "and"
    /// node is named by the choices it is made of, and no timer can be moved
    /// into an "and" node by path. Returns whether the timer now has the
    /// requested name.
    @discardableResult
    public func renameTimer(_ id: UUID, to name: String) -> Bool {
        let path = TimerPath(name)
        guard let old = data.timers.first(where: { $0.id == id }),
              let tree = treeAfterRenamingTimer(id, to: name) else { return false }
        let labels = path.components
        // Already its name: nothing to change or save.
        guard old.name != path.rawValue else { return true }
        let oldKey = old.topLevelKey
        let wasRootOwned = old.path.components.count == 1

        // Keep the color sensible as the timer changes group: moving into an
        // existing group inherits its color; a root timer that owned its color
        // keeps it across a rename; any other new group gets a fresh palette color.
        let newKey = labels[0]
        if newKey != oldKey, data.topLevelColors[newKey] == nil {
            if wasRootOwned, let owned = data.topLevelColors[oldKey] {
                data.topLevelColors[newKey] = owned
            } else {
                data.topLevelColors[newKey] = nextGroupColor()
            }
        }
        commitTree(tree)
        return true
    }

    /// Whether ``renameTimer(_:to:)`` would give the timer this name: for saying
    /// so while a name is being typed.
    public func canRenameTimer(_ id: UUID, to name: String) -> Bool {
        treeAfterRenamingTimer(id, to: name) != nil
    }

    /// The tree as it would be with timer `id` renamed to `name`, or `nil` when
    /// that name can't be taken (see ``renameTimer(_:to:)``).
    private func treeAfterRenamingTimer(_ id: UUID, to name: String) -> TimerTree? {
        let path = TimerPath(name)
        guard !path.isEmpty, !timerExists(atPath: name, excluding: id),
              !pathRunsThroughAndNode(name),
              let old = data.timers.first(where: { $0.id == id }),
              let lineage = data.tree.lineage(of: id), lineage.last?.kind == .leaf else { return nil }
        let labels = path.components
        var tree = data.tree
        guard old.name != path.rawValue else { return tree }
        if Array(labels.dropLast()) == old.folderComponents {
            tree.update(id) { $0.label = labels[labels.count - 1] }
        } else {
            guard let removed = tree.remove(id) else { return nil }
            var leaf = removed.node
            leaf.label = labels[labels.count - 1]
            tree.insertLeaf(leaf, inGroupAt: Array(labels.dropLast()), groupDate: now())
            tree.pruneEmptyGroups(among: lineage.dropLast().map(\.id))
        }
        // A folder still on that path: the timer would sit beside it under one name.
        guard tree.group(atLabels: labels) == nil else { return nil }
        return tree
    }

    /// Renames a folder, re-pathing every timer inside it (and its subfolders)
    /// while preserving each timer's stable `id`. For example renaming the folder
    /// `["Work", "Meetings"]` to "Syncs" turns `Work/Meetings/Standup` into
    /// `Work/Syncs/Standup`.
    ///
    /// `newName` may itself contain `/` to move the folder deeper, and may name a
    /// folder that already exists, which merges the two. Blank names, an empty
    /// `folderPath`, or a folder that doesn't exist are ignored.
    ///
    /// Paths are unique: if any re-pathed timer would land on the path of a timer
    /// outside the folder (e.g. merging into an existing folder with a same-named
    /// timer), nothing is renamed. Nor can a folder be moved or merged into an
    /// "and" node this way (a plain rename of one of its lists is fine).
    /// Returns whether the rename happened.
    @discardableResult
    public func renameFolder(_ folderPath: [String], to newName: String) -> Bool {
        let oldFolder = TimerPath(components: folderPath).components
        let newLeaf = TimerPath(newName)
        guard !oldFolder.isEmpty, !newLeaf.isEmpty,
              let node = data.tree.group(atLabels: oldFolder),
              let lineage = data.tree.lineage(of: node.id) else { return false }
        let newFolder = Array(oldFolder.dropLast()) + newLeaf.components
        guard newFolder != oldFolder else { return true }

        // Where each timer inside the folder would end up, against the timers
        // that stay where they are.
        let inside = data.timers.filter {
            let comps = $0.path.components
            return comps.count > oldFolder.count && Array(comps.prefix(oldFolder.count)) == oldFolder
        }
        let insideIDs = Set(inside.map(\.id))
        let rebased = inside.map {
            (newFolder + $0.path.components.dropFirst(oldFolder.count)).joined(separator: TimerPath.separator)
        }
        let staying = Set(data.timers.filter { !insideIDs.contains($0.id) }.map { $0.path.rawValue })
        guard !rebased.contains(where: staying.contains) else { return false }

        var tree = data.tree
        let ancestors = lineage.dropLast().map(\.id)
        let targetParentLabels = Array(newFolder.dropLast())
        let finalLabel = newFolder[newFolder.count - 1]
        let siblingTaken = tree.children(of: ancestors.last)
            .contains { $0.isGroup && $0.label == finalLabel && $0.id != node.id }
        if targetParentLabels == Array(oldFolder.dropLast()), !siblingTaken {
            // A plain rename: the node keeps its place, its kind and its id.
            tree.update(node.id) { $0.label = finalLabel }
        } else {
            // Moving deeper, or onto a folder that already exists (a merge).
            guard !pathRunsThroughAndNode(newFolder.joined(separator: TimerPath.separator)),
                  let removed = tree.remove(node.id) else { return false }
            var moved = removed.node
            moved.label = finalLabel
            let targetParent = tree.ensureGroups(
                targetParentLabels, date: now(), hint: (removed.parentID, removed.index)
            )
            tree.updateChildren(of: targetParent) { children in
                if let existing = children.firstIndex(where: { $0.isGroup && $0.label == finalLabel }) {
                    TimerTree.merge(moved.children, into: &children[existing].children)
                } else if targetParent == removed.parentID {
                    children.insert(moved, at: min(removed.index, children.count))
                } else {
                    children.append(moved)
                }
            }
            tree.pruneEmptyGroups(among: ancestors)
        }

        // Renaming a *top-level* folder carries its shared color to the new
        // name (deeper renames don't change the top-level color key).
        if oldFolder.count == 1, let newTop = newFolder.first, newTop != oldFolder[0],
           let color = data.topLevelColors[oldFolder[0]], data.topLevelColors[newTop] == nil {
            data.topLevelColors[newTop] = color
        }
        commitTree(tree)
        return true
    }

    /// Removes the timer with `id`. If it is currently running, its run is
    /// recorded first so no tracked time is lost. Historical entries are kept. A
    /// folder left with nothing in it goes too. For a timer made through an
    /// "and" node, the choices it was made of stay; only the timer is forgotten.
    public func removeTimer(_ id: UUID, at date: Date? = nil) {
        if data.activeRun?.timerID == id {
            recordActiveRun(stoppedAt: date ?? now())
        }
        if data.combinations.contains(where: { $0.id == id }) {
            commitTree(data.tree, combinations: data.combinations.filter { $0.id != id })
            return
        }
        var tree = data.tree
        if let lineage = tree.lineage(of: id), lineage.last?.kind == .leaf {
            tree.remove(id)
            tree.pruneEmptyGroups(among: lineage.dropLast().map(\.id))
        }
        commitTree(tree)
    }

    /// Reorders the top-level items, matching the semantics of SwiftUI's
    /// `onMove(perform:)`. With no folders this is the order of the timers.
    public func moveTimers(fromOffsets source: IndexSet, toOffset destination: Int) {
        moveItems(inFolder: [], fromOffsets: source, toOffset: destination)
    }

    /// Reorders the immediate children of `folder` (use `[]` for the root) —
    /// subfolders and direct timers, as the one list returned by
    /// ``contents(ofFolder:)``. `source`/`destination` index that `items` list,
    /// matching SwiftUI's `onMove(fromOffsets:toOffset:)`, so the folder-scoped
    /// Edit screen can wire straight to it.
    ///
    /// A subfolder moves as a whole, and reordering inside one folder never
    /// disturbs another folder's contents or the folder's own place within its
    /// parent: only this node's child list changes.
    public func moveItems(inFolder folder: [String], fromOffsets source: IndexSet, toOffset destination: Int) {
        let labels = TimerPath(components: folder).components
        var parentID: UUID?
        if !labels.isEmpty {
            guard let group = data.tree.group(atLabels: labels) else { return }
            parentID = group.id
        }
        moveChildren(of: parentID, fromOffsets: source, toOffset: destination)
    }

    // MARK: Editing the tree

    /// The and-or tree the timers are stored in.
    public var tree: TimerTree { data.tree }

    /// Reorders the children of the node with `parentID` (the top level for
    /// `nil`), with the semantics of SwiftUI's `onMove(fromOffsets:toOffset:)`.
    /// Offsets outside the list are ignored.
    public func moveChildren(of parentID: UUID?, fromOffsets source: IndexSet, toOffset destination: Int) {
        let count = data.tree.children(of: parentID).count
        guard !source.isEmpty, source.allSatisfy({ $0 >= 0 && $0 < count }),
              destination >= 0, destination <= count else { return }
        var tree = data.tree
        tree.moveChildren(of: parentID, fromOffsets: source, toOffset: destination)
        guard tree != data.tree else { return }
        commitTree(tree)
    }

    /// Whether `label` can be the name of a node under `parentID`: one path
    /// component (no `/`), not blank, and not already used by a sibling of the
    /// same sort (two groups, or two leaves, can't share a name; a timer and a
    /// folder can, as they always could).
    public func canUseLabel(_ label: String, forGroup isGroup: Bool, under parentID: UUID?, excluding id: UUID? = nil) -> Bool {
        let components = TimerPath(label).components
        guard components.count == 1 else { return false }
        return !data.tree.children(of: parentID).contains {
            $0.id != id && $0.isGroup == isGroup && $0.label == components[0]
        }
    }

    /// Adds a node at the end of the node with `parentID` (the top level for
    /// `nil`) and returns it, or `nil` if the label can't be used there (see
    /// ``canUseLabel(_:forGroup:under:excluding:)``) or the parent is a leaf.
    @discardableResult
    public func addNode(label: String, kind: TimerNode.Kind, under parentID: UUID?) -> TimerNode? {
        guard canUseLabel(label, forGroup: kind != .leaf, under: parentID) else { return nil }
        let node = TimerNode(label: TimerPath(label).components[0], kind: kind, createdAt: now())
        var tree = data.tree
        guard tree.updateChildren(of: parentID, { $0.append(node) }) else { return nil }
        commitTree(tree)
        return node
    }

    /// Changes a node's name and nothing else: it keeps its place, its children
    /// and its id, and every timer under it is renamed to match. Returns whether
    /// the label could be used.
    @discardableResult
    public func renameNode(_ id: UUID, to label: String) -> Bool {
        guard let lineage = data.tree.lineage(of: id), let node = lineage.last else { return false }
        let parentID = lineage.dropLast().last?.id
        guard canUseLabel(label, forGroup: node.isGroup, under: parentID, excluding: id) else { return false }
        let newLabel = TimerPath(label).components[0]
        guard newLabel != node.label else { return true }
        var tree = data.tree
        tree.update(id) { $0.label = newLabel }
        // A top-level node's color follows it to its new name.
        if parentID == nil, let color = data.topLevelColors[node.label], data.topLevelColors[newLabel] == nil {
            data.topLevelColors[newLabel] = color
        }
        commitTree(tree)
        return true
    }

    /// Makes a group an "or" node (pick one child) or an "and" node (pick from
    /// each child in turn). Leaves can't change kind.
    ///
    /// This changes which timers exist under the node: the leaves under an
    /// "and" node are choices, not timers, and the timers made through it don't
    /// exist once it is an "or" node again. Runs already recorded keep their
    /// names; a timer that stops existing while running is stopped and recorded.
    /// To turn a folder of folders into an "and" node *keeping* its timers, use
    /// ``convertFolderToAnd(_:)``.
    @discardableResult
    public func setNodeKind(_ id: UUID, to kind: TimerNode.Kind) -> Bool {
        guard kind != .leaf, let node = data.tree.node(id), node.isGroup else { return false }
        guard node.kind != kind else { return true }
        var tree = data.tree
        tree.update(id) { $0.kind = kind }
        commitTree(tree)
        return true
    }

    /// Whether ``convertFolderToAnd(_:)`` applies to the node with `id`.
    public func canConvertFolderToAnd(_ id: UUID) -> Bool {
        data.tree.canConvertToAnd(id)
    }

    /// Turns a folder of folders (`school/lecture/CSE 312`,
    /// `school/homework/CSE 312`, …) into an "and" node with two choices — first
    /// one of the former subfolders, then one of the timer names found in them —
    /// keeping every existing timer, with its id, its name and so its history.
    /// The two choices can then be renamed and reordered like any other node.
    @discardableResult
    public func convertFolderToAnd(_ id: UUID) -> Bool {
        var tree = data.tree
        guard let made = tree.convertToAnd(
            id, firstChoiceLabel: "Choice 1", secondChoiceLabel: "Choice 2", now: now()
        ) else { return false }
        commitTree(tree, combinations: data.combinations + made)
        return true
    }

    /// Removes the node with `id` and everything under it. Runs already
    /// recorded are kept; a timer that stops existing while running is stopped
    /// and recorded first.
    public func removeNode(_ id: UUID) {
        var tree = data.tree
        guard tree.remove(id) != nil else { return }
        commitTree(tree)
    }

    // MARK: Picking through the tree

    /// Where a series of picks (node ids, in the order tapped) has got to: what
    /// to offer next, or the leaves chosen once every choice is made.
    public func walk(_ picks: [UUID]) -> TreeWalk {
        data.tree.walk(picks)
    }

    /// How many of `picks` still fit the tree (see
    /// ``TimerTree/followablePickCount(_:)``).
    public func followablePickCount(_ picks: [UUID]) -> Int {
        data.tree.followablePickCount(picks)
    }

    /// What a grid shows after `picks`: a folder's contents, or the options of
    /// the choice an "and" node has got to, in the tree's order. Empty when the
    /// picks are complete. A pick that no longer fits the tree ends the walk
    /// where it stands (see ``TimerTree/walk(_:)``).
    public func browseItems(at picks: [UUID]) -> [BrowseItem] {
        guard case .choosing(let options, _, let insideAnd) = data.tree.walk(picks) else { return [] }
        let timers = Dictionary(data.timers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return options.compactMap { node in
            if node.isGroup { return .group(node) }
            if insideAnd { return .choice(node) }
            return timers[node.id].map { .timer($0) }
        }
    }

    /// The timer a complete set of picked `leaves` stands for, if it exists: the
    /// leaf itself for a plain timer, or the combination already made of exactly
    /// those leaves.
    public func timer(forLeaves leaves: [UUID]) -> TimerDefinition? {
        let picked = Set(leaves)
        let id: UUID?
        if leaves.count == 1, !data.combinations.contains(where: { Set($0.leaves) == picked }) {
            id = leaves[0]
        } else {
            id = data.combinations.first { Set($0.leaves) == picked }?.id
        }
        return id.flatMap { id in data.timers.first { $0.id == id } }
    }

    /// The leaves the timer with `id` is made of: the picks of a combination, or
    /// the timer's own leaf. Empty for an unknown id.
    public func leaves(ofTimer id: UUID) -> Set<UUID> {
        if let combination = data.combinations.first(where: { $0.id == id }) {
            return Set(combination.leaves)
        }
        return data.timers.contains { $0.id == id } ? [id] : []
    }

    /// Starts the timer that the picked `leaves` stand for, creating it the first
    /// time that combination is chosen. Returns the timer started, or `nil` if
    /// the leaves don't make a complete way through the tree.
    @discardableResult
    public func startTimer(forLeaves leaves: [UUID], at date: Date? = nil) -> TimerDefinition? {
        guard let timer = timerCreatingIfNeeded(forLeaves: leaves) else { return nil }
        startTimer(timer.id, at: date)
        return timer
    }

    /// The timer that the picked `leaves` stand for, created (and saved) the
    /// first time that combination is chosen, without starting it: for giving a
    /// run in History to a timer picked through an "and" node. `nil` if the
    /// leaves don't make a complete way through the tree.
    @discardableResult
    public func makeTimer(forLeaves leaves: [UUID]) -> TimerDefinition? {
        let known = data.combinations.count
        guard let timer = timerCreatingIfNeeded(forLeaves: leaves) else { return nil }
        if data.combinations.count != known { persist() }
        return timer
    }

    /// ``timer(forLeaves:)``, adding the combination when it is new. Does not
    /// save: the caller does.
    private func timerCreatingIfNeeded(forLeaves leaves: [UUID]) -> TimerDefinition? {
        if let existing = timer(forLeaves: leaves) { return existing }
        guard leaves.count > 0 else { return nil }
        let combination = TimerCombination(leaves: leaves, createdAt: now())
        let combinations = data.combinations + [combination]
        // Only keep it if the tree can name it (the leaves really are one way
        // through an "and" node).
        guard let made = data.tree.timers(combinations: combinations).first(where: { $0.id == combination.id })
        else { return nil }
        data.combinations = combinations
        ensureGroupColors()
        return made
    }

    /// Installs a changed tree: forgets combinations whose leaves are gone,
    /// stops (and records) a running timer that no longer exists, keeps the
    /// running timer's name in step with the tree, colors any new top-level
    /// group, and saves.
    private func commitTree(_ tree: TimerTree, combinations: [TimerCombination]? = nil) {
        let leaves = tree.leafIDs
        var updated = data
        updated.tree = tree
        updated.combinations = (combinations ?? data.combinations).filter { $0.leaves.allSatisfy(leaves.contains) }
        data = updated
        if let run = data.activeRun {
            if let timer = data.timers.first(where: { $0.id == run.timerID }) {
                if timer.name != run.timerName { data.activeRun?.timerName = timer.name }
            } else {
                recordActiveRun(stoppedAt: now())
            }
        }
        ensureGroupColors()
        persist()
    }

    // MARK: Editing recorded runs

    /// Adjusts the start/stop times of the completed entry with `id` (e.g. from
    /// dragging it on the history timeline). The two times are ordered, kept
    /// from overlapping the runs before and after it (see
    /// ``neighborBounds(forEntry:)``), and held at least `minimumDuration` apart
    /// where those neighbors leave room: see ``RunEditing``. Unknown ids are
    /// ignored.
    public func updateEntry(
        _ id: UUID,
        startedAt: Date,
        stoppedAt: Date,
        minimumDuration: TimeInterval = RunEditing.minimumDuration
    ) {
        guard let index = data.entries.firstIndex(where: { $0.id == id }) else { return }
        let bounds = neighborBounds(forEntry: id)
        guard let placed = RunEditing.interval(
            start: startedAt, end: stoppedAt,
            lowerBound: bounds.lower, upperBound: bounds.upper,
            minimumDuration: minimumDuration
        ) else { return }
        guard data.entries[index].startedAt != placed.start || data.entries[index].stoppedAt != placed.end else { return }
        var entry = data.entries.remove(at: index)
        entry.startedAt = placed.start
        entry.stoppedAt = placed.end
        insertEntry(entry)
        persist()
    }

    /// Puts `entry` into ``entries`` at its place in start order (after any
    /// that start at the same moment). Every recorded run goes through here,
    /// which is what keeps the list sorted.
    private func insertEntry(_ entry: TimeEntry) {
        let index = data.entries.firstIndex { $0.startedAt > entry.startedAt } ?? data.entries.count
        data.entries.insert(entry, at: index)
    }

    /// A document as the store keeps it, whatever shape it was read in: runs in
    /// start order (ties keep their order; an older build appended gap fills at
    /// the end), and no two sibling timers or folders with one name (see
    /// ``TimerTree/makeSiblingLabelsUnique()``). Applied to everything loaded,
    /// reloaded or restored. A document already in that shape comes back
    /// unchanged.
    static func normalized(_ document: TimecardData) -> TimecardData {
        var result = withSortedEntries(document)
        var tree = result.tree
        if tree.makeSiblingLabelsUnique() {
            result.tree = tree
            // A running timer that was renamed keeps its run under the new name.
            if let run = result.activeRun,
               let timer = result.timers.first(where: { $0.id == run.timerID }), timer.name != run.timerName {
                result.activeRun?.timerName = timer.name
            }
        }
        return result
    }

    private static func withSortedEntries(_ document: TimecardData) -> TimecardData {
        let entries = document.entries
        guard zip(entries, entries.dropFirst()).contains(where: { $0.startedAt > $1.startedAt }) else {
            return document
        }
        var sorted = document
        sorted.entries = entries.enumerated()
            .sorted { ($0.element.startedAt, $0.offset) < ($1.element.startedAt, $1.offset) }
            .map(\.element)
        return sorted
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
    public func neighborBounds(forEntry id: UUID) -> (lower: Date?, upper: Date?) {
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
    /// Mirrors ``neighborBounds(forEntry:)`` for the in-progress run, which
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
    /// handle on the timeline). Only the start moves — the end is always "now".
    /// It can't precede the previous run's end, and is kept `minimumDuration`
    /// before `now` where that run leaves room (see ``RunEditing``). No-op when
    /// idle.
    public func updateActiveRunStart(
        _ startedAt: Date,
        now: Date = Date(),
        minimumDuration: TimeInterval = RunEditing.minimumDuration
    ) {
        guard let run = data.activeRun else { return }
        let start = RunEditing.start(
            proposed: startedAt, end: now,
            lowerBound: neighborBoundsForActiveRun().lower,
            minimumDuration: minimumDuration
        )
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
    /// the run immediately before it; of the two, one whose timer still exists.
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
        var following: (id: UUID, name: String)?
        if let next = data.entries
            .filter({ $0.startedAt >= time })
            .min(by: { $0.startedAt < $1.startedAt }),
           next.startedAt < hi {
            hi = next.startedAt
            following = (next.timerID, next.timerName)
        }
        if let run = data.activeRun, run.startedAt >= time, run.startedAt < hi {
            hi = run.startedAt
            following = (run.timerID, run.timerName)
        }
        guard hi > lo else { return nil }

        // The run after the gap names the timer, else the one before it — but a
        // timer that has since been deleted is passed over for one that still
        // exists. (If neither does, the gap can still be filled, and the new run
        // reassigned in its details.)
        let preceding = (id: prev.timerID, name: prev.timerName)
        let candidates = [following, preceding].compactMap { $0 }
        let existing = Set(data.timers.map(\.id))
        let timer = candidates.first { existing.contains($0.id) } ?? candidates[0]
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
        insertEntry(entry)
        persist()
        return entry.id
    }

    /// The running run's id when a tap on blank timeline at `time` should open
    /// it for editing: the tap was below the "now" line (at or after `now`)
    /// and a timer is running. `nil` otherwise.
    ///
    /// The running block ends at the "now" line and can be a sliver when it is
    /// young or the timeline is zoomed out; the empty future below the line
    /// belongs to nothing else, so it is where the running run is picked up.
    public func runningRunID(forTapAt time: Date, now: Date = Date()) -> UUID? {
        guard loadError == nil, let run = data.activeRun, time >= now else { return nil }
        return run.id
    }

    // MARK: Export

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
