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

    func testProcessNameFilterMatchesCaseInsensitively() {
        let filter = LogQueryFilter(processName: "Claude Code")
        XCTAssertFalse(filter.isEmpty)
        XCTAssertEqual(filter.normalizedProcessName, "Claude Code")
        XCTAssertTrue(filter.matches(method: "POST", statusCode: 200, processName: "claude code"))
        XCTAssertTrue(filter.matches(method: "POST", statusCode: 200, processName: "Claude Code"))
        XCTAssertFalse(filter.matches(method: "POST", statusCode: 200, processName: "Cursor"))
        XCTAssertFalse(filter.matches(method: "POST", statusCode: 200, processName: nil))
    }

    func testBlankProcessNameFilterCountsAsEmpty() {
        let filter = LogQueryFilter(processName: "   ")
        XCTAssertTrue(filter.isEmpty)
        XCTAssertNil(filter.normalizedProcessName)
        XCTAssertTrue(filter.matches(method: "GET", statusCode: 200, processName: nil))
    }

    func testLogEntryDecodesAndEncodesProcessAttribution() throws {
        let json = """
        {"id":7,"timestamp":1798090875,"method":"POST","url":"https://api.anthropic.com/v1/messages","host":"api.anthropic.com","path":"/v1/messages","queryParams":null,"requestSize":10,"responseSize":20,"statusCode":200,"latency":0.25,"requestHeaders":"{}","responseHeaders":"{}","requestBodyContent":null,"responseBodyContent":null,"trafficCategory":"API","processName":"Claude Code","processId":4242}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let entry = try decoder.decode(LogEntry.self, from: Data(json.utf8))
        XCTAssertEqual(entry.processName, "Claude Code")
        XCTAssertEqual(entry.processId, 4242)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let roundTripped = try decoder.decode(LogEntry.self, from: try encoder.encode(entry))
        XCTAssertEqual(roundTripped.processName, "Claude Code")
        XCTAssertEqual(roundTripped.processId, 4242)
    }
}
