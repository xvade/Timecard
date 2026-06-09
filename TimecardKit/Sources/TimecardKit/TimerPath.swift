import Foundation

/// A timer's location in the folder hierarchy, parsed from its stored
/// `"Folder/Subfolder/Name"` string.
///
/// Folders are *derived* from these paths rather than stored as separate
/// entities: a timer named `"Work/Meetings/Standup"` lives in `Work › Meetings`
/// and displays as `"Standup"`. A name with no separator (e.g. `"Lunch"`) is a
/// root-level timer — which is exactly how every timer from before folders
/// existed is interpreted, so no migration is needed.
///
/// Parsing is forgiving: components are trimmed and empty ones dropped, so
/// `" Work / / Standup "` normalizes to `Work/Standup`.
public struct TimerPath: Equatable, Hashable {
    /// The separator between folder levels in the stored name.
    public static let separator = "/"

    /// Normalized, non-empty path components, e.g. `["Work", "Meetings", "Standup"]`.
    /// The last element is the timer; everything before it are folders.
    public let components: [String]

    /// Parses a stored name string into normalized components.
    public init(_ rawName: String) {
        self.components = rawName
            .components(separatedBy: TimerPath.separator)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Builds a path from already-separated components (each is trimmed and
    /// empties are dropped).
    public init(components: [String]) {
        self.components = components
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// `true` when the path has no usable components (e.g. blank input).
    public var isEmpty: Bool { components.isEmpty }

    /// The leaf shown to the user, e.g. `"Standup"`. Empty for an empty path.
    public var displayName: String { components.last ?? "" }

    /// The folder components containing this timer, e.g. `["Work", "Meetings"]`.
    /// Empty for a root-level timer.
    public var folderComponents: [String] { Array(components.dropLast()) }

    /// `true` when the timer sits at the root (no enclosing folders).
    public var isAtRoot: Bool { components.count <= 1 }

    /// The canonical stored form, e.g. `"Work/Meetings/Standup"`.
    public var rawValue: String { components.joined(separator: TimerPath.separator) }
}

/// One immediate child of a folder: either a subfolder or a timer sitting
/// directly inside it. Folders and timers are *peers* here so they can be
/// ordered — and reordered — together, rather than every folder always sorting
/// ahead of every timer.
public enum FolderItem: Identifiable, Equatable {
    /// An immediate subfolder, identified by its leaf name (e.g. "Meetings").
    case subfolder(String)
    /// A timer directly inside the folder.
    case timer(TimerDefinition)

    /// Stable identity for `ForEach` and for matching an item across a reorder.
    /// Subfolders key on name, timers on their (rename-stable) id; the prefixes
    /// keep the two namespaces from ever colliding.
    public var id: String {
        switch self {
        case .subfolder(let name): return "folder:" + name
        case .timer(let timer): return "timer:" + timer.id.uuidString
        }
    }

    /// `true` for a subfolder row — used to disable swipe-to-delete on folders.
    public var isFolder: Bool {
        if case .subfolder = self { return true }
        return false
    }
}

/// The immediate contents of one folder in the hierarchy. Returned by
/// `TimecardStore.contents(ofFolder:)` to drive the drill-down browser and the
/// folder-scoped Edit screen.
public struct FolderContents: Equatable {
    /// Direct child folder names, in first-appearance order.
    public let subfolders: [String]
    /// Timers directly in this folder (not in a subfolder), in stored order.
    public let timers: [TimerDefinition]
    /// Subfolders and direct timers interleaved in their display order. This is
    /// the authoritative ordering the browser and Edit screen render and the one
    /// `moveItems(inFolder:…)` rearranges; `subfolders`/`timers` are the same set
    /// split by kind, kept for counts and search.
    public let items: [FolderItem]

    public init(subfolders: [String], timers: [TimerDefinition], items: [FolderItem]) {
        self.subfolders = subfolders
        self.timers = timers
        self.items = items
    }

    /// `true` when the folder has neither subfolders nor timers.
    public var isEmpty: Bool { items.isEmpty }
}
