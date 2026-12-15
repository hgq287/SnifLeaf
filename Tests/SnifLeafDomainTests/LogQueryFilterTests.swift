//
//  LogQueryFilterTests.swift
//  SnifLeafDomainTests
//

import XCTest
import SnifLeafDomain

final class LogQueryFilterTests: XCTestCase {

    func testEmptyFilterMatchesEverything() {
        let filter = LogQueryFilter.none
        XCTAssertTrue(filter.isEmpty)
        XCTAssertTrue(filter.matches(method: "GET", statusCode: 200))
        XCTAssertTrue(filter.matches(method: "OPTIONS", statusCode: 0))
    }

    func testMethodsInOneGroupAreJoinedWithOr() {
        let filter = LogQueryFilter(methods: [.get, .post])
        XCTAssertTrue(filter.matches(method: "GET", statusCode: 200))
        XCTAssertTrue(filter.matches(method: "POST", statusCode: 500))
        XCTAssertFalse(filter.matches(method: "DELETE", statusCode: 200))
    }

    func testMethodsCompareWithoutCase() {
        XCTAssertTrue(LogQueryFilter(methods: [.patch]).matches(method: "patch", statusCode: 200))
    }

    func testOtherMeansNoneOfTheNamedMethods() {
        let filter = LogQueryFilter(methods: [.other])
        XCTAssertTrue(filter.matches(method: "OPTIONS", statusCode: 200))
        XCTAssertTrue(filter.matches(method: "head", statusCode: 200))
        for method in ["GET", "POST", "PUT", "PATCH", "DELETE", "get"] {
            XCTAssertFalse(filter.matches(method: method, statusCode: 200), method)
        }
    }

    func testStatusClassesUseHalfOpenRanges() {
        let filter = LogQueryFilter(statusClasses: [.success])
        XCTAssertTrue(filter.matches(method: "GET", statusCode: 200))
        XCTAssertTrue(filter.matches(method: "GET", statusCode: 299))
        XCTAssertFalse(filter.matches(method: "GET", statusCode: 300))
        XCTAssertFalse(filter.matches(method: "GET", statusCode: 199))
        XCTAssertEqual(LogStatusClass.serverError.codes, 500..<600)
        XCTAssertEqual(LogStatusClass.clientError.title, "4xx")
    }

    func testGroupsAreJoinedWithAnd() {
        let filter = LogQueryFilter(methods: [.get], statusClasses: [.clientError, .serverError])
        XCTAssertTrue(filter.matches(method: "GET", statusCode: 404))
        XCTAssertTrue(filter.matches(method: "GET", statusCode: 503))
        XCTAssertFalse(filter.matches(method: "GET", statusCode: 200))
        XCTAssertFalse(filter.matches(method: "POST", statusCode: 404))
    }

    func testToggleTurnsChipsOnAndOff() {
        var filter = LogQueryFilter.none
        filter.toggle(.get)
        filter.toggle(.success)
        XCTAssertEqual(filter, LogQueryFilter(methods: [.get], statusClasses: [.success]))
        filter.toggle(.get)
        filter.toggle(.success)
        XCTAssertEqual(filter, .none)
    }

    func testChipTitles() {
        XCTAssertEqual(LogMethodFilter.other.title, "Other")
        XCTAssertEqual(LogMethodFilter.delete.title, "DELETE")
        XCTAssertEqual(LogMethodFilter.allCases.count, 6)
    }
}
