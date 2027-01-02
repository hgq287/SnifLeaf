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


    func testGRDBReadOnlyReadsDatabaseWrittenByRustStore() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("snifleaf-rust-to-grdb-ro-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("snifleaf.sqlite3")
        let rustStore = try RustLogStore(databaseURL: dbURL)
        let entry = SnifLeafDomain.LogEntry(
            timestamp: Date(),
            method: "POST",
            url: "https://api.openai.com/v1/responses",
            host: "api.openai.com",
            path: "/v1/responses",
            queryParams: nil,
            requestSize: 120,
            responseSize: 340,
            statusCode: 200,
            latency: 0.42,
            requestHeaders: #"{"Content-Type":"application/json"}"#,
            responseHeaders: #"{"Content-Type":"application/json"}"#,
            requestBodyContent: Data(#"{"model":"gpt"}"#.utf8),
            responseBodyContent: Data(#"{"ok":true}"#.utf8),
            trafficCategory: .api,
            processName: "Cursor",
            processId: 77
        )
        try await rustStore.insert(entry)

        // Open read-only with GRDB without calling migrateDatabase().
        var config = Configuration()
        config.readonly = true
        let readOnlyPool = try DatabasePool(path: dbURL.path, configuration: config)
        let benchmarkService = BenchmarkService(dbPool: readOnlyPool)
        let categories = try await benchmarkService.fetchCategoryBenchmarks(since: nil)
        XCTAssertEqual(categories.count, 1)
        XCTAssertEqual(categories.first?.dimension, "API")
        XCTAssertEqual(categories.first?.requestCount, 1)

        let samples = try await benchmarkService.fetchLatencySamples(since: nil)
        XCTAssertEqual(samples.count, 1)
        XCTAssertEqual(samples.first?.statusCode, 200)
    }

    func testRustStoreMigratesAndReadsLegacyGRDBDatabaseWithNoDataLoss() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("snifleaf-legacy-grdb-to-rust-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("snifleaf.sqlite3")
        // Seed a legacy GRDB schema using old camelCase column names and without process or secret columns.
        do {
            let legacyPool = try DatabasePool(path: dbURL.path)
            try await legacyPool.write { db in
                try db.execute(sql: """
                    CREATE TABLE log_entries (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        timestamp DATETIME NOT NULL,
                        method TEXT NOT NULL,
                        url TEXT NOT NULL,
                        host TEXT NOT NULL,
                        path TEXT,
                        queryParams TEXT,
                        requestSize INTEGER NOT NULL,
                        responseSize INTEGER NOT NULL,
                        statusCode INTEGER NOT NULL,
                        latency DOUBLE NOT NULL,
                        requestHeaders TEXT,
                        responseHeaders TEXT,
                        requestBodyContent BLOB,
                        responseBodyContent BLOB,
                        trafficCategory TEXT NOT NULL COLLATE NOCASE
                    );
                """)
                try db.execute(
                    sql: """
                        INSERT INTO log_entries (
                            timestamp, method, url, host, path, queryParams,
                            requestSize, responseSize, statusCode, latency,
                            requestHeaders, responseHeaders, requestBodyContent, responseBodyContent, trafficCategory
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    arguments: [
                        "2026-12-20 10:00:00.000", "GET", "https://example.com/legacy", "example.com", "/legacy", nil,
                        32, 64, 200, 0.12,
                        #"{"Accept":"*/*"}"#, #"{"Content-Type":"text/plain"}"#, nil, Data("hello".utf8), "API",
                    ]
                )
            }
        }

        // Open with RustLogStore: migrates in place with zero data loss.
        let rustStore = try RustLogStore(databaseURL: dbURL)
        let rows = try await rustStore.fetchLogs(
            limit: 20,
            offset: 0,
            searchText: "",
            host: nil,
            filter: .none,
            sort: .newestFirst
        )
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.url, "https://example.com/legacy")
        XCTAssertEqual(rows.first?.trafficCategory, .api)
        XCTAssertEqual(rows.first?.statusCode, 200)

        let full = try await rustStore.fetchLog(by: rows[0].id!)
        XCTAssertEqual(full?.responseBodyContent, Data("hello".utf8))
    }

    func testRustStoreSavesFetchesAndDeletesLocalOriginals() async throws {
        let store = try RustLogStore.inMemory()
        let entry = SnifLeafDomain.LogEntry(
            timestamp: Date(),
            method: "POST",
            url: "https://api.example.com/v1/auth",
            host: "api.example.com",
            path: "/v1/auth",
            queryParams: nil,
            requestSize: 50,
            responseSize: 20,
            statusCode: 200,
            latency: 0.05,
            requestHeaders: #"{"Authorization":"[redacted]"}"#,
            responseHeaders: nil,
            requestBodyContent: nil,
            responseBodyContent: nil,
            trafficCategory: .api
        )
        let orig = LogEntryOriginal(
            logEntryId: 0,
            url: "https://api.example.com/v1/auth",
            requestHeaders: #"{"Authorization":"Bearer secret-original-value"}"#,
            responseHeaders: nil,
            requestBodyContent: nil,
            responseBodyContent: nil
        )
        try await store.appendWithOriginals([(log: entry, original: orig)])
        let logs = try await store.fetchLogs(limit: 10, offset: 0, searchText: "", host: nil, filter: .none, sort: .newestFirst)
        let savedId = try XCTUnwrap(logs.first?.id)

        let fetchedOrig = try await store.fetchOriginal(for: savedId)
        XCTAssertEqual(fetchedOrig?.logEntryId, savedId)
        XCTAssertEqual(fetchedOrig?.requestHeaders, #"{"Authorization":"Bearer secret-original-value"}"#)

        let removed = try await store.deleteAllOriginals()
        XCTAssertEqual(removed, 1)
        let afterClear = try await store.fetchOriginal(for: savedId)
        XCTAssertNil(afterClear)
    }
}
