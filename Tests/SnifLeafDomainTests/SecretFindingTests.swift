//
//  SecretFindingTests.swift
//  SnifLeafDomainTests
//

import XCTest
@testable import SnifLeafDomain

final class SecretFindingTests: XCTestCase {
    func testLogEntryCodablePreservesSecretFindings() throws {
        let finding = SecretFinding(
            ruleId: "github-classic-pat",
            ruleName: "GitHub Personal Access Token",
            severity: .high,
            location: .requestBody,
            maskedPreview: "ghp_...0000"
        )
        let entry = LogEntry(
            id: 42,
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            method: "POST",
            url: "https://api.example.com/v1/test",
            host: "api.example.com",
            path: "/v1/test",
            queryParams: nil,
            requestSize: 32,
            responseSize: 16,
            statusCode: 200,
            latency: 0.12,
            requestHeaders: nil,
            responseHeaders: nil,
            requestBodyContent: Data("{}".utf8),
            responseBodyContent: Data("{}".utf8),
            trafficCategory: .api,
            processName: "Claude Code",
            processId: 1234,
            secretFindings: [finding]
        )

        let data = try JSONEncoder().encode(entry)
        let decoded = try JSONDecoder().decode(LogEntry.self, from: data)
        XCTAssertEqual(decoded.secretFindingsCount, 1)
        XCTAssertEqual(decoded.secretFindings, [finding])
    }

    func testLogQueryFilterHasSecretsAndSearchBodies() {
        var filter = LogQueryFilter.none
        XCTAssertTrue(filter.isEmpty)
        XCTAssertFalse(filter.hasSecrets)
        XCTAssertFalse(filter.searchBodies)

        filter.hasSecrets = true
        XCTAssertFalse(filter.isEmpty)
        XCTAssertFalse(filter.matches(method: "GET", statusCode: 200, processName: "Cursor", secretFindingsCount: 0))
        XCTAssertTrue(filter.matches(method: "GET", statusCode: 200, processName: "Cursor", secretFindingsCount: 2))
    }
}
