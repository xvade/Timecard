import Foundation

// MARK: - TimerDefinition

/// A timer the user can start from the home screen (e.g. "Work", "Email").
///
/// A definition is identified by a stable `id` rather than its name, so that a
/// timer can be renamed without breaking the link to the runs it produced.
/// New optional fields (icon, default category, …) can be added later without
/// affecting stored data, thanks to the tolerant decoding here and in
/// ``TimecardData``.
public struct TimerDefinition: Identifiable, Codable, Equatable, Hashable {
    /// Stable identity, preserved across renames.
    public let id: UUID
    /// User-facing label shown on the button.
    public var name: String
    /// The button's color. See ``TimerColor``.
    public var color: TimerColor
    /// When the timer was first created. Useful for sorting / debugging.
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        color: TimerColor = .default,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, color, createdAt
    }

    // Tolerant decoding: `color` was added after the first release, so timers
    // saved without it fall back to the default rather than failing to load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        color = try container.decodeIfPresent(TimerColor.self, forKey: .color) ?? .default
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }

    // MARK: Folder path

    /// The timer's location in the folder hierarchy, parsed from ``name``.
    /// `name` is stored as a `"Folder/Sub/Leaf"` path; folders are derived from
    /// it. See ``TimerPath``.
    public var path: TimerPath { TimerPath(name) }

    /// The leaf name shown to the user (the part after the last `/`).
    public var displayName: String { path.displayName }

    /// The folders enclosing this timer, e.g. `["Work", "Meetings"]`. Empty when
    /// the timer is at the root.
    public var folderComponents: [String] { path.folderComponents }

    /// The key for this timer's color group: its first path component — the
    /// top-level folder it lives under (`"Work"` for `Work/Meetings/Standup`),
    /// or its own name for a root timer. Timers sharing this key share a color.
    public var topLevelKey: String { path.components.first ?? name }
}

// MARK: - TimeEntry

/// One completed run of a timer — the unit that becomes a single CSV row on
/// export. It records when the run started, when it stopped, and the name of
/// the timer at the moment it was recorded.
///
/// `timerName` is captured as a snapshot so that historical exports keep the
/// name the run was logged under, even if the timer is later renamed or deleted.
public struct TimeEntry: Identifiable, Codable, Equatable, Hashable {
    public let id: UUID
    /// The timer this run belongs to (stable across renames). Mutable so a run
    /// can be reassigned to a different timer when editing history.
    public var timerID: UUID
    /// The timer's name captured when this run was recorded.
    public var timerName: String
    /// Start/stop are mutable so a recorded run can be corrected (e.g. by editing
    /// it on the history timeline).
    public var startedAt: Date
    public var stoppedAt: Date

    public init(
        id: UUID = UUID(),
        timerID: UUID,
        timerName: String,
        startedAt: Date,
        stoppedAt: Date
    ) {
        self.id = id
        self.timerID = timerID
        self.timerName = timerName
        self.startedAt = startedAt
        self.stoppedAt = stoppedAt
    }

    /// Length of the run in seconds. Never negative for well-formed entries.
    public var duration: TimeInterval { stoppedAt.timeIntervalSince(startedAt) }
}

// MARK: - ActiveRun

/// The timer that is currently running, if any.
///
/// This is persisted alongside completed entries so an in-progress run survives
/// the app being backgrounded or terminated: on relaunch the elapsed time is
/// simply recomputed from `startedAt`, so the timer appears to keep running.
public struct ActiveRun: Codable, Equatable {
    /// Stable identity for the in-progress run, so it can be selected and edited
    /// on the history timeline just like a completed entry. Not a ``TimeEntry``
    /// id — the run isn't recorded until it stops.
    public let id: UUID
    /// The timer this run belongs to. Mutable so the run can be reassigned to a
    /// different timer while editing it in history.
    public var timerID: UUID
    /// Snapshot of the timer's name; updated if the running timer is renamed so
    /// the header reflects the change immediately.
    public var timerName: String
    /// Mutable so the start can be corrected by dragging it on the history
    /// timeline (only the start is editable; the end is always "now").
    public var startedAt: Date

    public init(id: UUID = UUID(), timerID: UUID, timerName: String, startedAt: Date) {
        self.id = id
        self.timerID = timerID
        self.timerName = timerName
        self.startedAt = startedAt
    }

    private enum CodingKeys: String, CodingKey { case id, timerID, timerName, startedAt }

    /// Tolerant decode: an `id` is minted for runs persisted before the field
    /// existed, so an in-progress run saved by an older build still loads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        timerID = try c.decode(UUID.self, forKey: .timerID)
        timerName = try c.decode(String.self, forKey: .timerName)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
    }

    /// Seconds elapsed since the run started, as of `date` (defaults to now).
    public func elapsed(asOf date: Date = Date()) -> TimeInterval {
        max(0, date.timeIntervalSince(startedAt))
    }

    /// Turns the in-progress run into a completed ``TimeEntry`` stopped at `date`.
    public func makeEntry(stoppedAt date: Date) -> TimeEntry {
        TimeEntry(
            timerID: timerID,
            timerName: timerName,
            startedAt: startedAt,
            stoppedAt: date
        )
    }
}

// MARK: - TimecardData

/// Why a stored document or a backup was rejected even though it is valid JSON.
public enum TimecardDataError: LocalizedError, Equatable {
    /// The file was written by a newer version of the app. Loading it here
    /// would drop whatever that version added, and the next save would make the
    /// loss permanent, so it is refused instead.
    case newerSchema(found: Int, supported: Int)
    /// A file offered as a backup holds no timers, runs or running timer —
    /// usually some unrelated JSON file, which the tolerant decoding accepts.
    case emptyBackup

    public var errorDescription: String? {
        switch self {
        case .newerSchema(let found, let supported):
            return "This data was saved by a newer version of Timecard (format \(found); this version reads up to \(supported)). Update the app to open it."
        case .emptyBackup:
            return "The file contains no timers or runs."
        }
    }
}

/// The root document that gets persisted to disk as JSON.
///
/// `schemaVersion` is stored so versions can tell files apart. Within a schema
/// version decoding is deliberately tolerant — a missing field falls back to a
/// sensible default and an unknown field is ignored — so a file from a slightly
/// older or newer build still loads. A file with a *higher* schema version is
/// refused (``TimecardDataError/newerSchema(found:supported:)``): its shape may
/// have changed in ways this build would silently discard.
public struct TimecardData: Codable, Equatable {
    /// Bump this when the on-disk shape changes in a way that needs migration.
    ///
    /// - 1: timers were a flat list of path names (`Work/Meetings/Standup`);
    ///   folders were derived from the paths.
    /// - 2: timers are stored as an and-or tree (``tree``), with the timers made
    ///   through "and" nodes in ``combinations``. The flat list is still written
    ///   (as `timers`) for anything that reads the file without knowing the tree,
    ///   but it is derived and ignored on load.
    public static let currentSchemaVersion = 2

    /// The version of the file this document was read from (or the current one
    /// for a document made in memory). It is always *written* as the current
    /// version.
    public var schemaVersion: Int
    /// The and-or tree the timers are stored in: the source of truth for which
    /// timers exist, what they are called and how they are arranged.
    public var tree: TimerTree {
        didSet { timers = tree.timers(combinations: combinations) }
    }
    /// The timers made of several picks through an "and" node.
    public var combinations: [TimerCombination] {
        didSet { timers = tree.timers(combinations: combinations) }
    }
    /// Every timer the tree defines, in display order, each named by its full
    /// path. Derived from ``tree`` and ``combinations``; kept up to date
    /// whenever either changes.
    public private(set) var timers: [TimerDefinition]
    /// Completed runs, conventionally kept in start order.
    public var entries: [TimeEntry]
    /// The run in progress, or `nil` when idle.
    public var activeRun: ActiveRun?
    /// Color per *top-level group*, keyed by a timer's first path component — a
    /// top-level folder name (`"Work"`) or a root timer's own name (`"Lunch"`).
    /// Every timer draws its color from its top-level group, so all timers in a
    /// folder share that folder's color and nested subfolders don't carry their
    /// own. Tolerant decode: files saved before colors moved to groups have this
    /// empty and are migrated from the per-timer ``TimerDefinition/color`` on load.
    public var topLevelColors: [String: TimerColor]

    public init(
        schemaVersion: Int = currentSchemaVersion,
        tree: TimerTree,
        combinations: [TimerCombination] = [],
        entries: [TimeEntry] = [],
        activeRun: ActiveRun? = nil,
        topLevelColors: [String: TimerColor] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.tree = tree
        self.combinations = combinations
        self.timers = tree.timers(combinations: combinations)
        self.entries = entries
        self.activeRun = activeRun
        self.topLevelColors = topLevelColors
    }

    /// A document whose tree is built from a flat list of path-named timers
    /// (folders become "or" nodes): how a version 1 file is read, and the short
    /// way to describe plain data.
    public init(
        schemaVersion: Int = currentSchemaVersion,
        timers: [TimerDefinition] = [],
        entries: [TimeEntry] = [],
        activeRun: ActiveRun? = nil,
        topLevelColors: [String: TimerColor] = [:]
    ) {
        self.init(
            schemaVersion: schemaVersion,
            tree: TimerTree(timers: timers),
            entries: entries,
            activeRun: activeRun,
            topLevelColors: topLevelColors
        )
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, tree, combinations, timers, entries, activeRun, topLevelColors
    }

    /// `true` when there is nothing in the document at all.
    public var isEmpty: Bool { tree.isEmpty && entries.isEmpty && activeRun == nil }

    /// Decodes a file the user picked to restore from. Unlike a plain decode
    /// this rejects a document with nothing in it, since any JSON object decodes
    /// "successfully" to an empty document.
    public static func decodeBackup(from raw: Data) throws -> TimecardData {
        let backup = try JSONDecoder().decode(TimecardData.self, from: raw)
        guard !backup.isEmpty else { throw TimecardDataError.emptyBackup }
        return backup
    }

    /// The document as JSON, in the one form used everywhere it is written —
    /// the data file, the backups and the JSON export — so any of them can be
    /// read back by ``decodeBackup(from:)``. Pretty-printed with sorted keys, so
    /// the files are readable and diff cleanly; dates keep their native numeric
    /// form so they round-trip exactly.
    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    // Tolerant decoding: any absent field uses its default rather than failing.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion)
            ?? Self.currentSchemaVersion
        guard schemaVersion <= Self.currentSchemaVersion else {
            throw TimecardDataError.newerSchema(found: schemaVersion, supported: Self.currentSchemaVersion)
        }
        if let stored = try container.decodeIfPresent(TimerTree.self, forKey: .tree) {
            tree = stored
            combinations = try container.decodeIfPresent([TimerCombination].self, forKey: .combinations) ?? []
        } else {
            // A file from before the tree (or one written by a tool that only
            // knows the flat list): build the tree from the path names.
            let flat = try container.decodeIfPresent([TimerDefinition].self, forKey: .timers) ?? []
            tree = TimerTree(timers: flat)
            combinations = []
        }
        timers = tree.timers(combinations: combinations)
        entries = try container.decodeIfPresent([TimeEntry].self, forKey: .entries) ?? []
        activeRun = try container.decodeIfPresent(ActiveRun.self, forKey: .activeRun)
        topLevelColors = try container.decodeIfPresent([String: TimerColor].self, forKey: .topLevelColors) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // Whatever version this was read from, what is written is the current shape.
        try container.encode(Self.currentSchemaVersion, forKey: .schemaVersion)
        try container.encode(tree, forKey: .tree)
        try container.encode(combinations, forKey: .combinations)
        // Derived, and ignored on load: written so the file can still be read as
        // a flat list of timers (older builds, the Toggl scripts, a spreadsheet).
        try container.encode(timers, forKey: .timers)
        try container.encode(entries, forKey: .entries)
        try container.encodeIfPresent(activeRun, forKey: .activeRun)
        try container.encode(topLevelColors, forKey: .topLevelColors)
    }
}
