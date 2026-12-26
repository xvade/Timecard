import Foundation

/// Where the Home grid is: what has been picked so far, and which page of the
/// resulting list is showing.
public struct BrowseLocation: Equatable {
    /// The ids of the tree nodes tapped to get here, in order; empty is the top
    /// of the tree. (What they lead to is ``TimerTree/walk(_:)``'s business: a
    /// folder's contents, or the next choice of an "and" node.)
    public var picks: [UUID]
    /// Zero-based page within that list.
    public var page: Int

    public init(picks: [UUID] = [], page: Int = 0) {
        self.picks = picks
        self.page = page
    }

    /// The first page of the top level: where Home starts and where the home
    /// button returns to.
    public static let home = BrowseLocation()
}

/// One button of a grid that browses the tree: on Home, and in History's
/// Change Timer picker.
public enum BrowseItem: Identifiable, Equatable {
    /// A folder, or an "and" node: tapping goes into it.
    case group(TimerNode)
    /// A timer: tapping picks it.
    case timer(TimerDefinition)
    /// One option of an "and" node's choice: tapping goes on to the next
    /// choice, or completes the combination.
    case choice(TimerNode)

    public var id: String {
        switch self {
        case .group(let node): return "group:" + node.id.uuidString
        case .timer(let timer): return "timer:" + timer.id.uuidString
        case .choice(let node): return "choice:" + node.id.uuidString
        }
    }
}

/// The steps taken through the Home grid since it was last at home, so the
/// back button can undo them one at a time: making a pick (opening a folder, or one
/// choice of an "and" node) and turning a page are each one step.
///
/// The grid doesn't scroll. A list with more items than fit is split into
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

    /// Shows what `picks` lead to, on its first page.
    public mutating func open(_ picks: [UUID]) {
        steps.append(BrowseLocation(picks: picks, page: 0))
    }

    /// Moves to the next page of the current list, wrapping to the first
    /// after the last. Does nothing when the list fits on one page.
    public mutating func showMore(pageCount: Int) {
        guard pageCount > 1 else { return }
        let page = min(current.page, pageCount - 1)
        steps.append(BrowseLocation(picks: current.picks, page: (page + 1) % pageCount))
    }

    /// Undoes steps until no more than `pickCount` picks are left: back to the
    /// list (and the page of it) that pick number `pickCount` was made from.
    /// Used when the last choice of an "and" node has been made, to return to
    /// where that node was tapped.
    public mutating func goBack(toPickCount pickCount: Int) {
        while steps.count > 1, current.picks.count > max(0, pickCount) {
            steps.removeLast()
        }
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
