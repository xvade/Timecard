import XCTest
@testable import TimecardKit

final class BrowseTrailTests: XCTestCase {
    private let work = UUID(), meetings = UUID(), standup = UUID()

    func testStartsAtHomeWithNothingToUndo() {
        let trail = BrowseTrail()
        XCTAssertEqual(trail.current, .home)
        XCTAssertFalse(trail.canGoBack)
        XCTAssertTrue(trail.isAtHome)
    }

    func testBackUndoesFolderOpensAndPageTurnsOneAtATime() {
        var trail = BrowseTrail()
        trail.showMore(pageCount: 3)                 // root, page 2
        trail.open([work])                         // Work, page 1
        trail.showMore(pageCount: 2)                 // Work, page 2
        XCTAssertEqual(trail.current, BrowseLocation(picks: [work], page: 1))

        trail.goBack()
        XCTAssertEqual(trail.current, BrowseLocation(picks: [work], page: 0))
        trail.goBack()
        XCTAssertEqual(trail.current, BrowseLocation(picks: [], page: 1),
                       "leaving a folder returns to the page it was opened from")
        trail.goBack()
        XCTAssertEqual(trail.current, .home)
        XCTAssertFalse(trail.canGoBack)
        trail.goBack()
        XCTAssertEqual(trail.current, .home, "back at the start does nothing")
    }

    func testMoreWrapsToTheFirstPageAfterTheLast() {
        var trail = BrowseTrail()
        trail.showMore(pageCount: 3)
        trail.showMore(pageCount: 3)
        XCTAssertEqual(trail.current.page, 2)
        trail.showMore(pageCount: 3)
        XCTAssertEqual(trail.current.page, 0)
        XCTAssertFalse(trail.isAtHome, "wrapped round is not the same as never having left: back still retraces")
        trail.goBack()
        XCTAssertEqual(trail.current.page, 2)
    }

    func testMoreDoesNothingWhenEverythingFits() {
        var trail = BrowseTrail()
        trail.showMore(pageCount: 1)
        XCTAssertTrue(trail.isAtHome)
    }

    func testMoreFromAPageThatNoLongerExistsStartsFromTheLastOne() {
        var trail = BrowseTrail()
        trail.showMore(pageCount: 4)
        trail.showMore(pageCount: 4)
        trail.showMore(pageCount: 4)                 // page 4 of 4
        // Timers were deleted; only two pages are left.
        trail.showMore(pageCount: 2)
        XCTAssertEqual(trail.current.page, 0)
    }

    func testHomeForgetsTheTrail() {
        var trail = BrowseTrail()
        trail.open([work])
        trail.open([work, meetings])
        trail.goHome()
        XCTAssertTrue(trail.isAtHome)
        XCTAssertFalse(trail.canGoBack)
    }

    func testGoBackToPickCountReturnsToTheListAPickWasMadeFrom() {
        var trail = BrowseTrail()
        trail.showMore(pageCount: 3)                 // top, page 1
        trail.open([work])                           // the pick that entered an "and" node
        trail.open([work, meetings])
        trail.showMore(pageCount: 2)
        trail.open([work, meetings, standup])
        trail.goBack(toPickCount: 0)
        XCTAssertEqual(trail.current, BrowseLocation(picks: [], page: 1))
        XCTAssertTrue(trail.canGoBack, "the page turn before it can still be undone")
        trail.goBack(toPickCount: -3)
        XCTAssertEqual(trail.current, BrowseLocation(picks: [], page: 1))
    }

    func testGoBackToPickCountKeepsShallowerSteps() {
        var trail = BrowseTrail()
        trail.open([work])
        trail.open([work, meetings])
        trail.open([work, meetings, standup])
        trail.goBack(toPickCount: 1)
        XCTAssertEqual(trail.current, BrowseLocation(picks: [work], page: 0))
        trail.goBack(toPickCount: 5)
        XCTAssertEqual(trail.current, BrowseLocation(picks: [work], page: 0))
    }
}

final class GridPagingTests: XCTestCase {
    func testRowCountFitsWholeRowsWithSpacingBetweenThem() {
        // Three 50-point rows need 50 + 8 + 50 + 8 + 50 = 166 points.
        XCTAssertEqual(GridPaging.rowCount(availableHeight: 166, minimumRowHeight: 50, spacing: 8), 3)
        XCTAssertEqual(GridPaging.rowCount(availableHeight: 165, minimumRowHeight: 50, spacing: 8), 2)
        XCTAssertEqual(GridPaging.rowCount(availableHeight: 600, minimumRowHeight: 52, spacing: 8), 10)
    }

    func testRowCountNeverDropsBelowTheMinimum() {
        // Even a sliver keeps one row of timers above the navigation row.
        XCTAssertEqual(GridPaging.rowCount(availableHeight: 10, minimumRowHeight: 50, spacing: 8), 2)
        XCTAssertEqual(GridPaging.rowCount(availableHeight: 0, minimumRowHeight: 50, spacing: 8), 2)
        XCTAssertEqual(GridPaging.rowCount(availableHeight: .infinity, minimumRowHeight: 50, spacing: 8), 2)
    }

    func testPageCount() {
        XCTAssertEqual(GridPaging.pageCount(itemCount: 0, itemsPerPage: 24), 1)
        XCTAssertEqual(GridPaging.pageCount(itemCount: 24, itemsPerPage: 24), 1)
        XCTAssertEqual(GridPaging.pageCount(itemCount: 25, itemsPerPage: 24), 2)
        XCTAssertEqual(GridPaging.pageCount(itemCount: 31, itemsPerPage: 3), 11)
    }

    func testItemRangeCoversEveryItemExactlyOnce() {
        let count = 31, perPage = 24
        let pages = GridPaging.pageCount(itemCount: count, itemsPerPage: perPage)
        let all = (0..<pages).flatMap { Array(GridPaging.itemRange(page: $0, itemCount: count, itemsPerPage: perPage)) }
        XCTAssertEqual(all, Array(0..<count))
        XCTAssertEqual(GridPaging.itemRange(page: 1, itemCount: count, itemsPerPage: perPage), 24..<31)
    }

    func testItemRangeClampsAPagePastTheEnd() {
        XCTAssertEqual(GridPaging.itemRange(page: 5, itemCount: 30, itemsPerPage: 24), 24..<30)
        XCTAssertEqual(GridPaging.itemRange(page: -1, itemCount: 30, itemsPerPage: 24), 0..<24)
        XCTAssertEqual(GridPaging.itemRange(page: 0, itemCount: 0, itemsPerPage: 24), 0..<0)
    }
}
