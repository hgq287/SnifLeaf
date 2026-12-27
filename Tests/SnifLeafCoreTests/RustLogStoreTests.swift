//
//  RustLogStoreTests.swift
//  SnifLeafCoreTests
//

import XCTest
import GRDB
import SnifLeafDomain
import SnifLeafRustCore
@testable import SnifLeafCore

final class RustLogStoreTests: XCTestCase {
    private func makeEntry(
        offsetSeconds: TimeInterval,
        method: String = "GET",
        host: String = "api.example.com",
        path: String = "/v1/items",
        statusCode: Int = 200,
        processName: String? = "Claude Code",
        body: String? = #"{"marker":"body-secret-needle"}"#,
        findings: [SecretFinding] = []
    ) -> SnifLeafDomain.LogEntry {
        SnifLeafDomain.LogEntry(
            timestamp: Date(timeIntervalSince1970: 1_766_800_000 + offsetSeconds),
            method: method,
            url: "https://\(host)\(path)",
            host: host,
            path: path,
            queryParams: nil,
            requestSize: 100,
            responseSize: 200,
            statusCode: statusCode,
            latency: 0.05,
            requestHeaders: #"{"Accept":"application/json"}"#,
            responseHeaders: #"{"Content-Type":"application/json"}"#,
            requestBodyContent: body.map { Data($0.utf8) },
            responseBodyContent: body.map { Data($0.utf8) },
            trafficCategory: .api,
            processName: processName,
            processId: 1234,
            secretFindingsCount: findings.count,
            secretFindings: findings
        )
    }

    func testRustLogStoreFullLifecycleAndKeysetPagination() async throws {
        let store = try RustLogStore.inMemory()
        let finding = SecretFinding(
            ruleId: "github-classic-pat",
            ruleName: "GitHub Personal Access Token",
            severity: .high,
            location: .requestBody,
            maskedPreview: "ghp_...0000"
        )

        let batch = [
            makeEntry(offsetSeconds: 1, method: "GET", host: "api.anthropic.com", path: "/v1/a", statusCode: 200, processName: "Claude Code"),
            makeEntry(offsetSeconds: 2, method: "POST", host: "api.openai.com", path: "/v1/b", statusCode: 201, processName: "Codex CLI", body: #"{"unique":"needle42"}"#, findings: [finding]),
            makeEntry(offsetSeconds: 3, method: "DELETE", host: "api.anthropic.com", path: "/v1/c", statusCode: 404, processName: "Claude Code"),
            makeEntry(offsetSeconds: 4, method: "OPTIONS", host: "api.cursor.sh", path: "/v1/d", statusCode: 500, processName: "Cursor"),
        ]
        try await store.insertBatch(batch)

        // List rows omit large bodies.
        let page1 = try await store.fetchLogs(limit: 2, cursor: nil, offset: 0, searchText: "", host: nil, filter: .none, sort: .newestFirst)
        XCTAssertEqual(page1.count, 2)
        XCTAssertNil(page1[0].requestBodyContent)
        XCTAssertNil(page1[0].responseBodyContent)
        XCTAssertEqual(page1[0].path, "/v1/d")

        let cursor = LogPageCursor(timestamp: page1[1].timestamp, id: try XCTUnwrap(page1[1].id))
        let page2 = try await store.fetchLogs(limit: 2, cursor: cursor, offset: 0, searchText: "", host: nil, filter: .none, sort: .newestFirst)
        XCTAssertEqual(page2.count, 2)
        XCTAssertEqual(page2[0].path, "/v1/b")

        // Single-row fetch restores full body bytes.
        let secretRowID = try XCTUnwrap(page2[0].id)
        let fetchedFull = try await store.fetchLog(by: secretRowID)
        let fullRow = try XCTUnwrap(fetchedFull)
        XCTAssertEqual(String(data: try XCTUnwrap(fullRow.responseBodyContent), encoding: .utf8), #"{"unique":"needle42"}"#)
        XCTAssertEqual(fullRow.secretFindingsCount, 1)

        // Opt-in body search.
        let bodyOffCount = try await store.fetchLogsCount(searchText: "needle42", host: nil, filter: LogQueryFilter(searchBodies: false))
        let bodyOnCount = try await store.fetchLogsCount(searchText: "needle42", host: nil, filter: LogQueryFilter(searchBodies: true))
        XCTAssertEqual(bodyOffCount, 0)
        XCTAssertEqual(bodyOnCount, 1)

        // Secrets and process filters.
        let secretCount = try await store.fetchLogsCount(searchText: "", host: nil, filter: LogQueryFilter(hasSecrets: true))
        XCTAssertEqual(secretCount, 1)
        let codexCount = try await store.fetchLogsCount(searchText: "", host: nil, filter: LogQueryFilter(processName: "Codex CLI"))
        XCTAssertEqual(codexCount, 1)

        // Delete + restore undo.
        let deleted = try await store.deleteLogs(ids: [secretRowID])
        XCTAssertEqual(deleted.count, 1)
        let afterDelete = try await store.fetchLog(by: secretRowID)
        XCTAssertNil(afterDelete)
        try await store.restoreLogs(deleted)
        let restored = try await store.fetchLog(by: secretRowID)
        XCTAssertEqual(restored?.id, secretRowID)

        // Summary and stats.
        let summary = try await store.fetchLogSummary()
        XCTAssertEqual(summary.totalCount, 4)
        XCTAssertEqual(summary.successCount, 2)
        XCTAssertEqual(summary.clientErrorCount, 1)
        XCTAssertEqual(summary.serverErrorCount, 1)

        let stats = try await store.fetchStats()
        XCTAssertEqual(stats.totalRows, 4)
        XCTAssertEqual(stats.rowsWithSecrets, 1)

        // Retention trims oldest rows.
        let removed = try await store.applyRetention(maxAgeDays: 0, maxRowCount: 2)
        XCTAssertEqual(removed, 2)
        let remainingCount = try await store.fetchLogsCount(searchText: "", host: nil, filter: .none)
        XCTAssertEqual(remainingCount, 2)
    }

    func testRustLogStoreInteroperatesWithGRDBDatabaseFile() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("interop.sqlite3")
        let rustStore = try RustLogStore(databaseURL: dbURL)
        try await rustStore.insert(makeEntry(offsetSeconds: 10, host: "interop.example.com", path: "/v1/rust"))

        // GRDB opens the exact same database file and reads the row written by Rust without errors.
        let pool = try DatabasePool(path: dbURL.path)
        let count: Int = try await pool.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM log_entries WHERE host = ?", arguments: ["interop.example.com"]) ?? 0
        }
        XCTAssertEqual(count, 1)
    }

    func testBenchmarkServiceQueriesFreshRustLogStoreDatabase() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("rust_benchmarks.sqlite3")
        let rustStore = try RustLogStore(databaseURL: dbURL)

        let now = Date()
        let apiOk = SnifLeafDomain.LogEntry(
            timestamp: now.addingTimeInterval(-30),
            method: "POST",
            url: "https://api.anthropic.com/v1/messages",
            host: "api.anthropic.com",
            path: "/v1/messages",
            queryParams: nil,
            requestSize: 200,
            responseSize: 500,
            statusCode: 200,
            latency: 0.42,
            requestHeaders: #"{"Content-Type":"application/json"}"#,
            responseHeaders: #"{"Content-Type":"application/json"}"#,
            requestBodyContent: Data(#"{"hello":"claude"}"#.utf8),
            responseBodyContent: Data(#"{"ok":true}"#.utf8),
            trafficCategory: .api,
            processName: "Claude Code",
            processId: 42
        )
        let apiErr = SnifLeafDomain.LogEntry(
            timestamp: now.addingTimeInterval(-10),
            method: "GET",
            url: "https://api.github.com/repos/hgq287/SnifLeaf",
            host: "api.github.com",
            path: "/repos/hgq287/SnifLeaf",
            queryParams: nil,
            requestSize: 50,
            responseSize: 120,
            statusCode: 500,
            latency: 1.25,
            requestHeaders: nil,
            responseHeaders: nil,
            requestBodyContent: nil,
            responseBodyContent: nil,
            trafficCategory: .others,
            processName: "Terminal",
            processId: 99
        )
        try await rustStore.insertBatch([apiOk, apiErr])

        // Open the same WAL database with GRDBManager + BenchmarkService (exact AppState flow).
        let pool = try DatabasePool(path: dbURL.path)
        let benchmarkService = BenchmarkService(dbPool: pool)

        // All Time (nil startDate) and windowed startDate both succeed with zero SQL errors.
        let allCategories = try await benchmarkService.fetchCategoryBenchmarks(since: nil)
        XCTAssertEqual(allCategories.count, 2)
        XCTAssertEqual(Set(allCategories.map(\.dimension)), ["API", "Others"])

        let recentCategories = try await benchmarkService.fetchCategoryBenchmarks(since: now.addingTimeInterval(-3600))
        XCTAssertEqual(recentCategories.count, 2)

        let endpoints = try await benchmarkService.fetchEndpointBenchmarks(since: nil, filterByUrlContains: nil)
        XCTAssertEqual(endpoints.count, 2)

        let samples = try await benchmarkService.fetchLatencySamples(since: nil)
        XCTAssertEqual(samples.count, 2)
        XCTAssertEqual(samples.map(\.statusCode), [200, 500])
    }
}
