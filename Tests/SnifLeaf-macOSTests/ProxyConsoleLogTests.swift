//
//  ProxyConsoleLogTests.swift
//  SnifLeaf-macOSTests
//
//  Which mitmdump lines the proxy console shows, how it trims old lines, and the status card words.
//

import XCTest

final class ProxyConsoleLogTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testSkipsPlaceholderJSONAndBlankLines() {
        var log = ProxyConsoleLog()
        XCTAssertFalse(log.append(output: "Idle", at: start))
        XCTAssertFalse(log.append(output: "   ", at: start))
        XCTAssertFalse(log.append(output: #"{"method":"GET","url":"https://a.test"}"#, at: start))
        XCTAssertTrue(log.lines.isEmpty)
    }

    func testKeepsReadableLinesTrimmedAndInOrder() {
        var log = ProxyConsoleLog()
        XCTAssertTrue(log.append(output: "  HTTP(S) proxy listening at *:8080.\n", at: start))
        XCTAssertTrue(log.append(output: "[::1]:52144: client connect", at: start.addingTimeInterval(1)))
        XCTAssertEqual(log.lines.map(\.text), ["HTTP(S) proxy listening at *:8080.", "[::1]:52144: client connect"])
        XCTAssertEqual(log.lines.map(\.id), [0, 1])
    }

    func testSameLineTwiceIsKeptTwice() {
        var log = ProxyConsoleLog()
        log.append(output: "client connect", at: start)
        log.append(output: "client connect", at: start)
        XCTAssertEqual(log.lines.count, 2)
        XCTAssertNotEqual(log.lines[0].id, log.lines[1].id)
    }

    func testDropsOldestLinesPastTheLimit() {
        var log = ProxyConsoleLog(limit: 3)
        for number in 1...5 { log.append(output: "line \(number)", at: start) }
        XCTAssertEqual(log.lines.map(\.text), ["line 3", "line 4", "line 5"])
        XCTAssertEqual(log.lines.first?.id, 2)
    }

    func testLimitIsAtLeastOne() {
        var log = ProxyConsoleLog(limit: 0)
        log.append(output: "a", at: start)
        log.append(output: "b", at: start)
        XCTAssertEqual(log.lines.map(\.text), ["b"])
    }

    func testNoticesAreAlwaysAdded() {
        var log = ProxyConsoleLog()
        log.appendNotice("Proxy stopped.", kind: .warning, at: start)
        XCTAssertEqual(log.lines.first?.text, "Proxy stopped.")
        XCTAssertEqual(log.lines.first?.kind, .warning)
    }

    func testKinds() {
        XCTAssertEqual(ProxyConsoleLog.kind(of: "Loading script snifleaf_inspector.py"), .good)
        XCTAssertEqual(ProxyConsoleLog.kind(of: "HTTP(S) proxy listening at *:8080."), .good)
        XCTAssertEqual(ProxyConsoleLog.kind(of: "Client TLS handshake failed."), .warning)
        XCTAssertEqual(ProxyConsoleLog.kind(of: "ERROR: address already in use"), .warning)
        XCTAssertEqual(ProxyConsoleLog.kind(of: "Connection refused"), .warning)
        XCTAssertEqual(ProxyConsoleLog.kind(of: "[::1]:52144: client connect"), .plain)
        // A warning word wins over a good one.
        XCTAssertEqual(ProxyConsoleLog.kind(of: "listening failed"), .warning)
    }

    func testTimeTextPadsEachPart() {
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(ProxyConsoleLog.timeText(Date(timeIntervalSince1970: 3_723), timeZone: utc), "01:02:03")
        XCTAssertEqual(ProxyConsoleLog.timeText(Date(timeIntervalSince1970: 0), timeZone: utc), "00:00:00")
    }

    func testStatusText() {
        let running = ProxyStatusText(isRunning: true, address: "127.0.0.1:8080")
        XCTAssertEqual(running.title, "Proxy is running")
        XCTAssertEqual(running.message, "Capturing HTTP and HTTPS traffic sent to 127.0.0.1:8080.")
        XCTAssertEqual(running.status, "Active")
        XCTAssertEqual(running.buttonTitle, "Stop Proxy")

        let stopped = ProxyStatusText(isRunning: false, address: "127.0.0.1:8080")
        XCTAssertEqual(stopped.title, "Proxy is stopped")
        XCTAssertEqual(stopped.status, "Inactive")
        XCTAssertEqual(stopped.buttonTitle, "Start Proxy")
    }
}