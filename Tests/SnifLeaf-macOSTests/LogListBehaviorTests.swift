//
//  LogListBehaviorTests.swift
//  SnifLeaf-macOSTests
//
//  The new requests banner and the keyboard rules of Live Logs. The model files are
//  compiled into this test target directly, so the app does not need to launch.
//

import XCTest

final class NewRequestsBannerTests: XCTestCase {

    func testNoBannerWhileAtTopInTheDefaultOrder() {
        var banner = NewRequestsBanner()
        banner.logArrived(isAtTop: true, isDefaultSort: true)
        XCTAssertFalse(banner.isVisible)
        XCTAssertEqual(banner.count, 0)
    }

    func testCountsWhileScrolledDown() {
        var banner = NewRequestsBanner()
        banner.logArrived(isAtTop: false, isDefaultSort: true)
        banner.logArrived(isAtTop: false, isDefaultSort: true)
        XCTAssertTrue(banner.isVisible)
        XCTAssertEqual(banner.title, "2 new requests")
    }

    func testCountsInAnotherOrderEvenAtTheTop() {
        var banner = NewRequestsBanner()
        banner.logArrived(isAtTop: true, isDefaultSort: false)
        XCTAssertEqual(banner.title, "1 new request")
    }

    func testReachingTheTopClearsOnlyInTheDefaultOrder() {
        var banner = NewRequestsBanner()
        banner.logArrived(isAtTop: false, isDefaultSort: false)
        banner.reachedTop(isDefaultSort: false)
        XCTAssertEqual(banner.count, 1, "in another order the rows are still not in the list")
        banner.reachedTop(isDefaultSort: true)
        XCTAssertEqual(banner.count, 0)
    }

    func testReloadClearsTheCount() {
        var banner = NewRequestsBanner()
        banner.logArrived(isAtTop: false, isDefaultSort: true)
        banner.listReloaded()
        XCTAssertFalse(banner.isVisible)
    }

    func testShowScrollsOrResetsTheSort() {
        var banner = NewRequestsBanner()
        banner.logArrived(isAtTop: false, isDefaultSort: true)
        XCTAssertEqual(banner.show(isDefaultSort: true), .scrollToTop)
        XCTAssertEqual(banner.count, 0)

        banner.logArrived(isAtTop: true, isDefaultSort: false)
        XCTAssertEqual(banner.show(isDefaultSort: false), .resetSortAndScrollToTop)
        XCTAssertEqual(banner.count, 0)
    }
}

final class LogListKeyboardTests: XCTestCase {

    func testEscapeClearsSearchFirstThenFilters() {
        XCTAssertEqual(LogListKeyboard.escapeAction(searchText: "api", hasFilters: true), .clearSearch)
        XCTAssertEqual(LogListKeyboard.escapeAction(searchText: "", hasFilters: true), .clearFilters)
        XCTAssertEqual(LogListKeyboard.escapeAction(searchText: "", hasFilters: false), .nothing)
    }

    func testArrowsWithNoSelectionPickTheFirstRow() {
        let ids: [Int64?] = [5, 4, 3]
        XCTAssertEqual(LogListKeyboard.selection(after: nil, step: 1, in: ids), 5)
        XCTAssertEqual(LogListKeyboard.selection(after: nil, step: -1, in: ids), 5)
    }

    func testArrowsMoveOneRow() {
        let ids: [Int64?] = [5, 4, 3]
        XCTAssertEqual(LogListKeyboard.selection(after: 4, step: 1, in: ids), 3)
        XCTAssertEqual(LogListKeyboard.selection(after: 4, step: -1, in: ids), 5)
    }

    func testArrowsStopAtTheEnds() {
        let ids: [Int64?] = [5, 4, 3]
        XCTAssertEqual(LogListKeyboard.selection(after: 5, step: -1, in: ids), 5)
        XCTAssertEqual(LogListKeyboard.selection(after: 3, step: 1, in: ids), 3)
    }

    func testSelectionThatLeftTheListStartsAgainAtTheTop() {
        let ids: [Int64?] = [5, 4, 3]
        XCTAssertEqual(LogListKeyboard.selection(after: 99, step: 1, in: ids), 5)
    }

    func testEmptyListSelectsNothing() {
        let ids: [Int64?] = []
        XCTAssertNil(LogListKeyboard.selection(after: nil, step: 1, in: ids) ?? nil)
    }
}
