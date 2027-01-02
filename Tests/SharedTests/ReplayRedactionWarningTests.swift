//
//  ReplayRedactionWarningTests.swift
//  SharedTests
//

import XCTest
import Shared
import SnifLeafDomain

final class ReplayRedactionWarningTests: XCTestCase {

    func testWarnsWhenURLContainsRedactedPlaceholder() {
        let log = LogEntry(
            id: 1,
            timestamp: Date(),
            method: "GET",
            url: "https://api.example.com/items?api_key=[redacted:secret-param]",
            host: "api.example.com",
            path: "/items",
            queryParams: #"{"api_key":"[redacted:secret-param]"}"#,
            requestSize: 10,
            responseSize: 20,
            statusCode: 200,
            latency: 0.1,
            requestHeaders: nil,
            responseHeaders: nil,
            requestBodyContent: nil,
            responseBodyContent: nil,
            trafficCategory: .api
        )

        let draft = ReplayRequestDraft(from: log)
        XCTAssertTrue(draft.hadRedactedURL)
        XCTAssertFalse(draft.hadRedactedHeaders)
        XCTAssertFalse(draft.hadRedactedBody)
        XCTAssertTrue(draft.hasRedactedValues)
        XCTAssertEqual(draft.redactedLocations, ["URL"])
        XCTAssertEqual(draft.activeRedactedLocations, ["URL"])
    }

    func testWarnsWhenRequestBodyContainsRedactedPlaceholder() {
        let log = LogEntry(
            id: 2,
            timestamp: Date(),
            method: "POST",
            url: "https://api.example.com/login",
            host: "api.example.com",
            path: "/login",
            queryParams: nil,
            requestSize: 45,
            responseSize: 20,
            statusCode: 200,
            latency: 0.1,
            requestHeaders: #"{"Content-Type":"application/json"}"#,
            responseHeaders: nil,
            requestBodyContent: Data(#"{"password":"[redacted:secret-field]"}"#.utf8),
            responseBodyContent: nil,
            trafficCategory: .api
        )

        var draft = ReplayRequestDraft(from: log)
        XCTAssertFalse(draft.hadRedactedURL)
        XCTAssertFalse(draft.hadRedactedHeaders)
        XCTAssertTrue(draft.hadRedactedBody)
        XCTAssertEqual(draft.redactedLocations, ["request body"])
        XCTAssertEqual(draft.activeRedactedLocations, ["request body"])

        // Once the user replaces the placeholder, activeRedactedLocations clears.
        draft.bodyText = #"{"password":"fresh-test-password"}"#
        XCTAssertTrue(draft.activeRedactedLocations.isEmpty)
    }

    func testWarnsWhenSecretFindingsPointToURLHeaderAndBody() {
        let findings = [
            SecretFinding(ruleId: "r1", ruleName: "Rule 1", severity: .high, location: .url, maskedPreview: "abc...1234"),
            SecretFinding(ruleId: "r2", ruleName: "Rule 2", severity: .high, location: .requestHeader, maskedPreview: "def...5678"),
            SecretFinding(ruleId: "r3", ruleName: "Rule 3", severity: .medium, location: .requestBody, maskedPreview: "ghi...9012"),
        ]
        let log = LogEntry(
            id: 3,
            timestamp: Date(),
            method: "POST",
            url: "https://api.example.com/data",
            host: "api.example.com",
            path: "/data",
            queryParams: nil,
            requestSize: 45,
            responseSize: 20,
            statusCode: 200,
            latency: 0.1,
            requestHeaders: #"{"X-Api-Key":"[redacted]"}"#,
            responseHeaders: nil,
            requestBodyContent: Data(#"{"token":"custom"}"#.utf8),
            responseBodyContent: nil,
            trafficCategory: .api,
            secretFindingsCount: 3,
            secretFindings: findings
        )

        let draft = ReplayRequestDraft(from: log)
        XCTAssertTrue(draft.hadRedactedURL)
        XCTAssertTrue(draft.hadRedactedHeaders)
        XCTAssertTrue(draft.hadRedactedBody)
        XCTAssertEqual(draft.redactedLocations, ["URL", "headers", "request body"])
    }
}
