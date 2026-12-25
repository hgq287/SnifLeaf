//
//  LogExportFormatterTests.swift
//  SnifLeaf-macOSTests
//

import XCTest
import SnifLeafDomain

final class LogExportFormatterTests: XCTestCase {

    func testShellSingleQuoteEscapesQuotesAndSpecialChars() {
        XCTAssertEqual(LogExportFormatter.shellSingleQuote("plain"), "'plain'")
        XCTAssertEqual(LogExportFormatter.shellSingleQuote("it's $HOME"), "'it'\\''s $HOME'")
    }

    func testCurlCommandSkipsTransportHeadersAndIncludesBody() {
        let log = LogEntry(
            id: 1,
            timestamp: Date(timeIntervalSince1970: 1_798_090_875),
            method: "POST",
            url: "https://api.example.com/v1/items?q=a'b",
            host: "api.example.com",
            path: "/v1/items",
            queryParams: nil,
            requestSize: 16,
            responseSize: 2,
            statusCode: 201,
            latency: 0.1,
            requestHeaders: "{\"Host\":\"api.example.com\",\"Content-Length\":\"16\",\"Content-Type\":\"application/json\",\"Authorization\":\"[redacted]\",\":authority\":\"api.example.com\"}",
            responseHeaders: nil,
            requestBodyContent: Data("{\"name\":\"leaf\"}".utf8),
            responseBodyContent: nil,
            trafficCategory: .api
        )

        let curl = LogExportFormatter.curlCommand(for: log)
        XCTAssertTrue(curl.contains("curl -X POST 'https://api.example.com/v1/items?q=a'\\''b'"))
        XCTAssertTrue(curl.contains("-H 'Authorization: [redacted]'"))
        XCTAssertTrue(curl.contains("-H 'Content-Type: application/json'"))
        XCTAssertFalse(curl.contains("Host:"))
        XCTAssertFalse(curl.contains("Content-Length:"))
        XCTAssertFalse(curl.contains(":authority"))
        XCTAssertTrue(curl.contains("--data-raw '{\"name\":\"leaf\"}'"))
    }

    func testCurlCommandSkipsTruncatedBody() {
        let log = LogEntry(
            id: 2,
            timestamp: Date(),
            method: "PUT",
            url: "https://api.example.com/upload",
            host: "api.example.com",
            path: "/upload",
            queryParams: nil,
            requestSize: 200_000,
            responseSize: 0,
            statusCode: 200,
            latency: 0.2,
            requestHeaders: nil,
            responseHeaders: nil,
            requestBodyContent: Data("[Content Truncated: 200000 bytes]".utf8),
            responseBodyContent: nil,
            trafficCategory: .api
        )

        let curl = LogExportFormatter.curlCommand(for: log)
        XCTAssertFalse(curl.contains("--data-raw"))
    }

    func testJSONAndCurlScriptExport() throws {
        let log = LogEntry(
            id: 3,
            timestamp: Date(timeIntervalSince1970: 1_798_090_875),
            method: "GET",
            url: "https://example.com/health",
            host: "example.com",
            path: "/health",
            queryParams: nil,
            requestSize: 0,
            responseSize: 2,
            statusCode: 200,
            latency: 0.01,
            requestHeaders: nil,
            responseHeaders: nil,
            requestBodyContent: nil,
            responseBodyContent: nil,
            trafficCategory: .api
        )

        let json = try LogExportFormatter.jsonString(for: [log])
        XCTAssertTrue(json.contains("\"url\" : \"https:\\/\\/example.com\\/health\""))

        let script = LogExportFormatter.curlScript(for: [log])
        XCTAssertTrue(script.hasPrefix("#!/bin/sh\n"))
        XCTAssertTrue(script.contains("curl -X GET 'https://example.com/health'"))
    }
}
