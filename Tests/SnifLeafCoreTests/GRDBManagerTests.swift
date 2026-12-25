//
//  GRDBManagerTests.swift
//  SnifLeafCoreTests
//
//  Created by Hg Q. on 30/6/25.
//

import XCTest
import GRDB
import SnifLeafDomain
@testable import SnifLeafCore

final class GRDBManagerTests: XCTestCase {

    var dbPool: DatabasePool!
    var grdbManager: GRDBManager!
    var testDBURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        testDBURL = dir.appendingPathComponent("test_snifleaf.sqlite3")
        grdbManager = GRDBManager.shared
        grdbManager.openDatabase(databaseURL: testDBURL)
        grdbManager.migrateDatabase()
    }

    override func tearDownWithError() throws {
        grdbManager = nil
        dbPool = nil
        try super.tearDownWithError()
    }

    func testDatabaseInitialization() async throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: testDBURL.path), "Database file should exist")
        XCTAssertNil(grdbManager.startupError)
    }

    func testNocaseIndexesAreCreatedByMigration() async throws {
        let indexNames: [String] = try await grdbManager.dbPool.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'index'")
        }
        XCTAssertTrue(indexNames.contains("idx_log_entries_host_nocase_id"))
        XCTAssertTrue(indexNames.contains("idx_log_entries_path_nocase_id"))
        XCTAssertTrue(indexNames.contains("idx_log_entries_method_nocase_id"))
        XCTAssertTrue(indexNames.contains("idx_log_entries_status_timestamp_id"))
    }

    func testInsertLogEntry() async throws {
        let logEntry = LogEntry(
            id: nil, timestamp: Date(), method: "GET", url: "/test", host: "example.com",
            path: nil, queryParams: nil, requestSize: 100, responseSize: 200, statusCode: 200, latency: 0.1,
            requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil,
            trafficCategory: .others
        )
        grdbManager.insertLogEntry(log: logEntry)

        let fetchedLogs = try await grdbManager.fetchAllLogs()
        XCTAssertEqual(fetchedLogs.count, 1)
        XCTAssertEqual(fetchedLogs.first?.url, "/test")
    }

    func testInsertBatchAndLazyBodyLoading() async throws {
        let body = Data("{\"hello\":\"world\"}".utf8)
        let batch = (0..<3).map { i in
            LogEntry(
                id: nil,
                timestamp: Date().addingTimeInterval(TimeInterval(-i)),
                method: "POST",
                url: "https://example.com/batch/\(i)",
                host: "example.com",
                path: "/batch/\(i)",
                queryParams: nil,
                requestSize: body.count,
                responseSize: body.count,
                statusCode: 201,
                latency: 0.1,
                requestHeaders: "{\"Content-Type\":\"application/json\"}",
                responseHeaders: "{\"Content-Type\":\"application/json\"}",
                requestBodyContent: body,
                responseBodyContent: body,
                trafficCategory: .api
            )
        }

        let saved = try await grdbManager.insertLogEntriesBatch(batch)
        XCTAssertEqual(saved.count, 3)
        XCTAssertTrue(saved.allSatisfy { $0.id != nil })

        // List query must skip body blobs to keep scrolling fast.
        let listRows = try await grdbManager.fetchLogs(limit: 10, offset: 0, searchText: "")
        XCTAssertEqual(listRows.count, 3)
        XCTAssertTrue(listRows.allSatisfy { $0.requestBodyContent == nil && $0.responseBodyContent == nil })

        // Detail query loads the full bodies on demand.
        let firstId = try XCTUnwrap(listRows.first?.id)
        let fullRow = try await grdbManager.fetchLog(by: firstId)
        XCTAssertEqual(fullRow?.requestBodyContent, body)
        XCTAssertEqual(fullRow?.responseBodyContent, body)
    }

    func testKeysetPaginationForNewestFirst() async throws {
        let base = Date()
        let batch = (0..<5).map { i in
            LogEntry(
                id: nil,
                timestamp: base.addingTimeInterval(TimeInterval(-i)),
                method: "GET",
                url: "https://example.com/page/\(i)",
                host: "example.com",
                path: "/page/\(i)",
                queryParams: nil,
                requestSize: 10,
                responseSize: 20,
                statusCode: 200,
                latency: 0.05,
                requestHeaders: nil,
                responseHeaders: nil,
                requestBodyContent: nil,
                responseBodyContent: nil,
                trafficCategory: .others
            )
        }
        _ = try await grdbManager.insertLogEntriesBatch(batch)

        let page1 = try await grdbManager.fetchLogs(limit: 2, offset: 0, searchText: "", sort: .newestFirst, cursor: nil)
        XCTAssertEqual(page1.map(\.url), ["https://example.com/page/0", "https://example.com/page/1"])

        let last = try XCTUnwrap(page1.last)
        let cursor = LogPageCursor(timestamp: last.timestamp, id: try XCTUnwrap(last.id))
        let page2 = try await grdbManager.fetchLogs(limit: 2, offset: 2, searchText: "", sort: .newestFirst, cursor: cursor)
        XCTAssertEqual(page2.map(\.url), ["https://example.com/page/2", "https://example.com/page/3"])
    }

    func testDeleteAndRestoreForUndo() async throws {
        let body = Data("payload".utf8)
        let saved = try await grdbManager.insertLogEntriesBatch([
            LogEntry(
                id: nil, timestamp: Date(), method: "DELETE", url: "https://example.com/item/1", host: "example.com",
                path: "/item/1", queryParams: nil, requestSize: body.count, responseSize: 0, statusCode: 204, latency: 0.05,
                requestHeaders: nil, responseHeaders: nil, requestBodyContent: body, responseBodyContent: nil,
                trafficCategory: .api
            )
        ])
        let id = try XCTUnwrap(saved.first?.id)

        let removed = try await grdbManager.deleteLogEntries(ids: [id])
        XCTAssertEqual(removed.count, 1)
        let afterDelete = try await grdbManager.fetchAllLogs()
        XCTAssertEqual(afterDelete.count, 0)

        try await grdbManager.restoreLogEntries(removed)
        let restored = try await grdbManager.fetchAllLogs()
        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored.first?.requestBodyContent, body)
    }

    func testRetentionDeletesOldAndExcessRows() async throws {
        let now = Date()
        let oldDate = now.addingTimeInterval(-10 * 86_400)
        let batch = [
            LogEntry(id: nil, timestamp: oldDate, method: "GET", url: "https://example.com/old", host: "example.com", path: "/old", queryParams: nil, requestSize: 0, responseSize: 0, statusCode: 200, latency: 0.1, requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil, trafficCategory: .others),
            LogEntry(id: nil, timestamp: now.addingTimeInterval(-30), method: "GET", url: "https://example.com/r1", host: "example.com", path: "/r1", queryParams: nil, requestSize: 0, responseSize: 0, statusCode: 200, latency: 0.1, requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil, trafficCategory: .others),
            LogEntry(id: nil, timestamp: now.addingTimeInterval(-20), method: "GET", url: "https://example.com/r2", host: "example.com", path: "/r2", queryParams: nil, requestSize: 0, responseSize: 0, statusCode: 200, latency: 0.1, requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil, trafficCategory: .others),
            LogEntry(id: nil, timestamp: now.addingTimeInterval(-10), method: "GET", url: "https://example.com/r3", host: "example.com", path: "/r3", queryParams: nil, requestSize: 0, responseSize: 0, statusCode: 200, latency: 0.1, requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil, trafficCategory: .others),
        ]
        _ = try await grdbManager.insertLogEntriesBatch(batch)

        let deleted = try await grdbManager.applyRetention(maxAgeDays: 7, maxRowCount: 2, now: now)
        XCTAssertEqual(deleted, 2)
        let remaining = try await grdbManager.fetchAllLogs()
        XCTAssertEqual(remaining.map(\.url), ["https://example.com/r3", "https://example.com/r2"])
    }

    func testFetchLogEntriesWithLimitAndOffset() async throws {
        for i in 0..<5 {
            let logEntry = LogEntry(
                id: nil, timestamp: Date().addingTimeInterval(TimeInterval(-i)), method: "GET", url: "/test\(i)", host: "example.com",
                path: nil, queryParams: nil, requestSize: 100, responseSize: 200, statusCode: 200, latency: 0.1,
                requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil,
                trafficCategory: .others
            )
            grdbManager.insertLogEntry(log: logEntry)
        }

        let fetchedLogs = await grdbManager.fetchLogEntries(limit: 3)
        XCTAssertEqual(fetchedLogs.count, 3)

        let fetchedLogsWithOffset = await grdbManager.fetchLogEntries(limit: 2, offset: 2)
        XCTAssertEqual(fetchedLogsWithOffset.count, 2)
        XCTAssertEqual(fetchedLogsWithOffset.first?.url, "/test2")
    }

    func testFetchLogById() async throws {
        let logEntry = LogEntry(
            id: nil, timestamp: Date(), method: "POST", url: "/item", host: "api.example.com",
            path: nil, queryParams: nil, requestSize: 150, responseSize: 250, statusCode: 201, latency: 0.2,
            requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil,
            trafficCategory: .others
        )
        grdbManager.insertLogEntry(log: logEntry)
        let insertedLogs = try await grdbManager.fetchAllLogs()
        let firstLogId = try XCTUnwrap(insertedLogs.first?.id)

        let fetchedLog = try await grdbManager.fetchLog(by: Int64(firstLogId))
        XCTAssertNotNil(fetchedLog)
        XCTAssertEqual(fetchedLog?.method, "POST")
    }

    func testFilterLogsBySearchText() async throws {
        await insertTestLogs()

        let filteredLogsByURL = try await grdbManager.filterLogs(searchText: "example.com/api")
        XCTAssertEqual(filteredLogsByURL.count, 2)

        let filteredLogsByMethod = try await grdbManager.filterLogs(searchText: "PUT")
        XCTAssertEqual(filteredLogsByMethod.count, 1)

        let filteredLogsByStatusCode = try await grdbManager.filterLogs(searchText: "404")
        XCTAssertEqual(filteredLogsByStatusCode.count, 1)
    }

    func testFetchLogsWithLimitOffsetAndSearchText() async throws {
        await insertTestLogs()

        let fetchedLogs = try await grdbManager.fetchLogs(limit: 1, offset: 1, searchText: "example.com")
        XCTAssertEqual(fetchedLogs.count, 1)
        XCTAssertTrue(fetchedLogs.first?.url.contains("example.com") ?? false)
    }

    func testDeleteAllLogEntries() async throws {
        await insertTestLogs()

        await grdbManager.deleteAllLogEntries()
        let allLogs = try await grdbManager.fetchAllLogs()
        XCTAssertTrue(allLogs.isEmpty)
    }

    private func insertTestLogs() async {
        grdbManager.insertLogEntry(log: LogEntry(id: nil, timestamp: Date(), method: "GET", url: "https://example.com/api/data", host: "example.com", path: nil, queryParams: nil, requestSize: 200, responseSize: 300, statusCode: 200, latency: 0.15, requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil, trafficCategory: .others))
        grdbManager.insertLogEntry(log: LogEntry(id: nil, timestamp: Date(), method: "POST", url: "https://example.com/api/items", host: "example.com", path: nil, queryParams: nil, requestSize: 250, responseSize: 350, statusCode: 201, latency: 0.20, requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil, trafficCategory: .others))
        grdbManager.insertLogEntry(log: LogEntry(id: nil, timestamp: Date(), method: "PUT", url: "https://anothersite.com/resource", host: "anothersite.com", path: nil, queryParams: nil, requestSize: 180, responseSize: 280, statusCode: 200, latency: 0.10, requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil, trafficCategory: .others))
        grdbManager.insertLogEntry(log: LogEntry(id: nil, timestamp: Date(), method: "GET", url: "https://example.com/error", host: "example.com", path: nil, queryParams: nil, requestSize: 100, responseSize: 150, statusCode: 404, latency: 0.08, requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil, trafficCategory: .others))
    }
}
