import Foundation

/// Where the Home grid is: which folder, and which page of it.
public struct BrowseLocation: Equatable {
    /// Folder path components; empty is the root.
    public var folder: [String]
    /// Zero-based page within the folder.
    public var page: Int

    public init(folder: [String] = [], page: Int = 0) {
        self.folder = folder
        self.page = page
    }

    /// The first page of the root: where Home starts and where the home
    /// button returns to.
    public static let home = BrowseLocation()
}

/// The steps taken through the Home grid since it was last at home, so the
/// back button can undo them one at a time: opening a folder and turning a
/// page are each one step.
///
/// The grid doesn't scroll. A folder with more items than fit is split into
/// pages, and the "more" button moves to the next one, wrapping to the first
/// after the last.
public struct BrowseTrail: Equatable {
    /// Every location visited, oldest first; never empty, starts at home.
    public private(set) var steps: [BrowseLocation] = [.home]

    public init() {}

    public var current: BrowseLocation { steps[steps.count - 1] }

    /// Whether there is a step to undo.
    public var canGoBack: Bool { steps.count > 1 }

    /// Whether the grid is showing the first page of the root with nothing to
    /// undo (the home button would do nothing).
    public var isAtHome: Bool { steps == [.home] }

    /// Opens `folder`, on its first page.
    public mutating func open(_ folder: [String]) {
        steps.append(BrowseLocation(folder: folder, page: 0))
    }

    /// Moves to the next page of the current folder, wrapping to the first
    /// after the last. Does nothing when the folder fits on one page.
    public mutating func showMore(pageCount: Int) {
        guard pageCount > 1 else { return }
        let page = min(current.page, pageCount - 1)
        steps.append(BrowseLocation(folder: current.folder, page: (page + 1) % pageCount))
    }

    /// Undoes the last step. Does nothing at the start of the trail.
    public mutating func goBack() {
        guard canGoBack else { return }
        steps.removeLast()
    }

    /// Returns to the first page of the root and forgets the steps taken.
    public mutating func goHome() {
        steps = [.home]
    }
}

/// How a list of items is split into pages of a grid that doesn't scroll.
public enum GridPaging {
    /// How many rows of at least `minimumRowHeight` fit in `availableHeight`
    /// with `spacing` between them; never fewer than `minimumRows`.
    public static func rowCount(
        availableHeight: Double,
        minimumRowHeight: Double,
        spacing: Double,
        minimumRows: Int = 2
    ) -> Int {
        guard minimumRowHeight > 0, availableHeight.isFinite else { return minimumRows }
        let fitting = Int(((availableHeight + spacing) / (minimumRowHeight + spacing)).rounded(.down))
        return max(minimumRows, fitting)
    }

    /// Pages needed for `itemCount` items; an empty list still has one page.
    public static func pageCount(itemCount: Int, itemsPerPage: Int) -> Int {
        guard itemsPerPage > 0, itemCount > 0 else { return 1 }
        return (itemCount + itemsPerPage - 1) / itemsPerPage
    }

    /// The indices of the items on `page`. A page past the end (the folder
    /// shrank while it was showing) gives the last page.
    public static func itemRange(page: Int, itemCount: Int, itemsPerPage: Int) -> Range<Int> {
        guard itemsPerPage > 0, itemCount > 0 else { return 0..<0 }
        let last = pageCount(itemCount: itemCount, itemsPerPage: itemsPerPage) - 1
        let clamped = min(max(0, page), last)
        let start = clamped * itemsPerPage
        return start..<min(itemCount, start + itemsPerPage)
    }
}
