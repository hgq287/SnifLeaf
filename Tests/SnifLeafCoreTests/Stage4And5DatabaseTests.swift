//
//  Stage4And5DatabaseTests.swift
//  SnifLeafCoreTests
//

import XCTest
@testable import SnifLeafCore
import SnifLeafDomain

final class Stage4And5DatabaseTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let dbURL = tempDir.appendingPathComponent("stage45-test.sqlite3")
        GRDBManager.shared.openDatabase(databaseURL: dbURL)
        XCTAssertNil(GRDBManager.shared.migrateDatabase())
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testSecretFindingsPersistAndFilterByHasSecrets() async throws {
        let finding = SecretFinding(
            ruleId: "aws-access-key-id",
            ruleName: "AWS Access Key ID",
            severity: .high,
            location: .requestBody,
            maskedPreview: "AKIA...MPLE"
        )
        let clean = SnifLeafCore.LogEntry(from: SnifLeafDomain.LogEntry(
            timestamp: Date(),
            method: "GET",
            url: "https://api.example.com/clean",
            host: "api.example.com",
            path: "/clean",
            queryParams: nil,
            requestSize: 10,
            responseSize: 20,
            statusCode: 200,
            latency: 0.05,
            requestHeaders: nil,
            responseHeaders: nil,
            requestBodyContent: Data("hello world".utf8),
            responseBodyContent: Data("ok".utf8),
            trafficCategory: .api,
            processName: "Cursor"
        ))
        let flagged = SnifLeafCore.LogEntry(from: SnifLeafDomain.LogEntry(
            timestamp: Date(),
            method: "POST",
            url: "https://api.example.com/upload",
            host: "api.example.com",
            path: "/upload",
            queryParams: nil,
            requestSize: 50,
            responseSize: 20,
            statusCode: 200,
            latency: 0.08,
            requestHeaders: nil,
            responseHeaders: nil,
            requestBodyContent: Data("payload needle_token_xyz".utf8),
            responseBodyContent: Data("response_marker_abc".utf8),
            trafficCategory: .api,
            processName: "Claude Code",
            secretFindings: [finding]
        ))

        _ = try await GRDBManager.shared.insertLogEntriesBatch([clean, flagged])

        let secretFilter = LogQueryFilter(hasSecrets: true)
        let flaggedRows = try await GRDBManager.shared.fetchLogs(limit: 20, offset: 0, searchText: "", host: nil, filter: secretFilter)
        XCTAssertEqual(flaggedRows.count, 1)
        XCTAssertEqual(flaggedRows.first?.toDomain().secretFindings, [finding])

        // Opt-in body search: off by default, matches when enabled.
        let withoutBodies = try await GRDBManager.shared.fetchLogs(
            limit: 20, offset: 0, searchText: "needle_token_xyz", host: nil, filter: LogQueryFilter(searchBodies: false)
        )
        XCTAssertEqual(withoutBodies.count, 0)

        let withBodiesReq = try await GRDBManager.shared.fetchLogs(
            limit: 20, offset: 0, searchText: "needle_token_xyz", host: nil, filter: LogQueryFilter(searchBodies: true)
        )
        XCTAssertEqual(withBodiesReq.count, 1)

        let withBodiesRes = try await GRDBManager.shared.fetchLogs(
            limit: 20, offset: 0, searchText: "response_marker_abc", host: nil, filter: LogQueryFilter(searchBodies: true)
        )
        XCTAssertEqual(withBodiesRes.count, 1)
    }

    func testLogFilterSQLIncludesHasSecretsClause() {
        let clause = LogFilterSQL.clause(for: LogQueryFilter(hasSecrets: true))
        XCTAssertEqual(clause?.sql, "\"secretFindingsCount\" > 0")
    }
}
