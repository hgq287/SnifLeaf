//
//  SourceAppFilterTests.swift
//  SnifLeaf-macOSTests
//

import XCTest
import SnifLeafDomain

final class SourceAppFilterTests: XCTestCase {
    func testProcessLogCountIdentityAndEquality() {
        let first = ProcessLogCount(processName: "Cursor", count: 14)
        let second = ProcessLogCount(processName: "Cursor", count: 14)
        XCTAssertEqual(first.id, "Cursor")
        XCTAssertEqual(first, second)
    }

    func testLogSortKeyIncludesProcessName() {
        XCTAssertTrue(LogSortKey.allCases.contains(.processName))
    }

    func testLogQueryFilterCombinesMethodStatusAndProcessName() {
        let filter = LogQueryFilter(
            methods: [.post],
            statusClasses: [.success],
            processName: "Claude Code"
        )
        XCTAssertTrue(filter.matches(method: "POST", statusCode: 200, processName: "Claude Code"))
        XCTAssertFalse(filter.matches(method: "GET", statusCode: 200, processName: "Claude Code"))
        XCTAssertFalse(filter.matches(method: "POST", statusCode: 500, processName: "Claude Code"))
        XCTAssertFalse(filter.matches(method: "POST", statusCode: 200, processName: "Codex CLI"))
    }
}
