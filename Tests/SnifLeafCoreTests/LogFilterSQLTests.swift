//
//  LogFilterSQLTests.swift
//  SnifLeafCoreTests
//
//  Checks the SQL built for the method and status chips, then runs it against a
//  throwaway database in the temp folder, together with search, host, sort and paging.
//

import XCTest
import GRDB
import SnifLeafDomain
@testable import SnifLeafCore

final class LogFilterSQLTests: XCTestCase {

    // MARK: - SQL text

    func testNoChipsGiveNoClause() {
        XCTAssertNil(LogFilterSQL.clause(for: .none))
    }

    func testNamedMethodsBecomeOneInList() {
        let clause = LogFilterSQL.clause(for: LogQueryFilter(methods: [.post, .get]))
        XCTAssertEqual(clause?.sql, "(UPPER(\"method\") IN (?, ?))")
        // Chip order, not the order of the set.
        XCTAssertEqual(clause?.arguments, ["GET".databaseValue, "POST".databaseValue])
    }

    func testOtherBecomesNotIn() {
        let clause = LogFilterSQL.clause(for: LogQueryFilter(methods: [.other]))
        XCTAssertEqual(clause?.sql, "(UPPER(\"method\") NOT IN (?, ?, ?, ?, ?))")
        XCTAssertEqual(clause?.arguments, ["GET", "POST", "PUT", "PATCH", "DELETE"].map(\.databaseValue))
    }

    func testNamedAndOtherAreJoinedWithOr() {
        let clause = LogFilterSQL.clause(for: LogQueryFilter(methods: [.delete, .other]))
        XCTAssertEqual(clause?.sql, "(UPPER(\"method\") IN (?) OR UPPER(\"method\") NOT IN (?, ?, ?, ?, ?))")
        XCTAssertEqual(clause?.arguments.count, 6)
    }

    func testStatusClassesBecomeRanges() {
        let clause = LogFilterSQL.clause(for: LogQueryFilter(statusClasses: [.serverError, .success]))
        XCTAssertEqual(
            clause?.sql,
            "((\"statusCode\" >= ? AND \"statusCode\" < ?) OR (\"statusCode\" >= ? AND \"statusCode\" < ?))"
        )
        XCTAssertEqual(clause?.arguments, [200, 300, 500, 600].map(\.databaseValue))
    }

    func testGroupsAreJoinedWithAnd() {
        let clause = LogFilterSQL.clause(for: LogQueryFilter(methods: [.get], statusClasses: [.clientError]))
        XCTAssertEqual(clause?.sql, "(UPPER(\"method\") IN (?)) AND ((\"statusCode\" >= ? AND \"statusCode\" < ?))")
        XCTAssertEqual(clause?.arguments, ["GET".databaseValue, 400.databaseValue, 500.databaseValue])
    }

    func testSQLHasNoValuesInIt() {
        let everything = LogQueryFilter(methods: Set(LogMethodFilter.allCases), statusClasses: Set(LogStatusClass.allCases))
        let sql = LogFilterSQL.clause(for: everything)?.sql ?? ""
        for value in ["GET", "POST", "DELETE", "200", "500"] {
            XCTAssertFalse(sql.contains(value), "the SQL should only hold placeholders, found \(value)")
        }
    }

    // MARK: - Against a database

    private var manager: GRDBManager!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        manager = GRDBManager.shared
        manager.openDatabase(databaseURL: dir.appendingPathComponent("filter_test.sqlite3"))
        manager.migrateDatabase()
    }

    // 12 rows: methods cycle GET, POST, get, OPTIONS; status codes cycle 200, 301, 404, 503.
    // Ids 1 to 12, newest last. Hosts alternate a.test and b.test.
    private func insertRows() async throws {
        let methods = ["GET", "POST", "get", "OPTIONS"]
        let codes = [200, 301, 404, 503]
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        for i in 0..<12 {
            let log = LogEntry(
                id: nil, timestamp: start.addingTimeInterval(Double(i)), method: methods[i % 4],
                url: "https://example.test/item/\(i)", host: i % 2 == 0 ? "a.test" : "b.test",
                path: "/item/\(i)", queryParams: nil, requestSize: 1, responseSize: 1,
                statusCode: codes[(i / 4 + i) % 4], latency: 0.01,
                requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil,
                trafficCategory: .others
            )
            _ = try await manager.insertLogEntryAsync(log)
        }
    }

    private func expected(_ keep: (String, Int, String) -> Bool) async throws -> [Int64] {
        let all = try await manager.fetchAllLogs()
        return all.filter { keep($0.method, $0.statusCode, $0.host ?? "") }
            .sorted { $0.timestamp > $1.timestamp }
            .compactMap(\.id)
    }

    func testDatabaseResultsMatchTheSwiftRules() async throws {
        try await insertRows()
        let filters: [LogQueryFilter] = [
            LogQueryFilter(methods: [.get]),
            LogQueryFilter(methods: [.other]),
            LogQueryFilter(methods: [.post, .other]),
            LogQueryFilter(statusClasses: [.redirect, .serverError]),
            LogQueryFilter(methods: [.get], statusClasses: [.success, .clientError]),
            LogQueryFilter(methods: [.put]),
        ]
        for filter in filters {
            let rows = try await manager.fetchLogs(limit: 100, offset: 0, searchText: "", filter: filter)
            let count = try await manager.fetchLogsCount(searchText: "", filter: filter)
            let want = try await expected { method, code, _ in filter.matches(method: method, statusCode: code) }
            XCTAssertEqual(rows.compactMap(\.id), want, "\(filter)")
            XCTAssertEqual(count, want.count, "\(filter)")
        }
    }

    func testChipsCombineWithSearchAndHost() async throws {
        try await insertRows()
        let filter = LogQueryFilter(methods: [.get])
        let rows = try await manager.fetchLogs(limit: 100, offset: 0, searchText: "item", host: "a.test", filter: filter)
        let count = try await manager.fetchLogsCount(searchText: "item", host: "a.test", filter: filter)
        let want = try await expected { method, code, host in
            host == "a.test" && filter.matches(method: method, statusCode: code)
        }
        XCTAssertFalse(want.isEmpty)
        XCTAssertEqual(rows.compactMap(\.id), want)
        XCTAssertEqual(count, want.count)
    }

    func testPagesWithAFilterDoNotSkipOrRepeatRows() async throws {
        try await insertRows()
        let filter = LogQueryFilter(statusClasses: [.success, .redirect, .clientError])
        var seen: [Int64] = []
        var offset = 0
        while true {
            let page = try await manager.fetchLogs(limit: 2, offset: offset, searchText: "", filter: filter, sort: .newestFirst)
            if page.isEmpty { break }
            seen += page.compactMap(\.id)
            offset += page.count
        }
        let want = try await expected { method, code, _ in filter.matches(method: method, statusCode: code) }
        XCTAssertEqual(seen, want)
        XCTAssertEqual(Set(seen).count, seen.count)
    }

    func testProcessNameClauseAndTopProcessesQuery() async throws {
        let clause = LogFilterSQL.clause(for: LogQueryFilter(processName: "Cursor"))
        XCTAssertEqual(clause?.sql, "\"processName\" = ? COLLATE NOCASE")
        XCTAssertEqual(clause?.arguments, ["Cursor".databaseValue])

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let samples: [(String, Int, String?, Int?)] = [
            ("https://api.example.com/1", 200, "Cursor", 101),
            ("https://api.example.com/2", 200, "cursor", 102),
            ("https://api.example.com/3", 201, "Claude Code", 202),
            ("https://api.example.com/4", 200, nil, nil),
        ]
        for (idx, item) in samples.enumerated() {
            let entry = LogEntry(
                timestamp: base.addingTimeInterval(TimeInterval(idx)),
                method: "GET",
                url: item.0,
                host: "api.example.com",
                path: "/\(idx + 1)",
                queryParams: nil,
                requestSize: 0,
                responseSize: 10,
                statusCode: item.1,
                latency: 0.05,
                requestHeaders: "{}",
                responseHeaders: "{}",
                requestBodyContent: nil,
                responseBodyContent: nil,
                trafficCategory: .api,
                processName: item.2,
                processId: item.3
            )
            _ = try await manager.insertLogEntryAsync(entry)
        }

        let cursorRows = try await manager.fetchLogs(
            limit: 50,
            offset: 0,
            searchText: "",
            filter: LogQueryFilter(processName: "Cursor")
        )
        XCTAssertEqual(cursorRows.count, 2)
        XCTAssertEqual(Set(cursorRows.compactMap(\.processId)), Set([101, 102]))

        let searchRows = try await manager.fetchLogs(limit: 50, offset: 0, searchText: "Claude")
        XCTAssertEqual(searchRows.count, 1)
        XCTAssertEqual(searchRows.first?.processName, "Claude Code")

        let topProcesses = try await manager.fetchTopProcesses(limit: 5)
        XCTAssertEqual(topProcesses.count, 2)
        XCTAssertEqual(topProcesses[0].processName.lowercased(), "cursor")
        XCTAssertEqual(topProcesses[0].count, 2)
        XCTAssertEqual(topProcesses[1].processName, "Claude Code")
        XCTAssertEqual(topProcesses[1].count, 1)
    }
}
