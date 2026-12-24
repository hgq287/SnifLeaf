//
//  GRDBManager.swift
//  SnifLeafCore
//
//  Created by Hg Q. on 3/6/25.
//

import Foundation
import Combine
import GRDB
import SnifLeafDomain

public class GRDBManager: ObservableObject {
    public static let shared = GRDBManager()

    public var dbPool: DatabasePool!

    private init() {
        print("GRDBManager: Initialized")
    }
    
    public func openDatabase(databaseURL: URL) {
        do {
            dbPool = try DatabasePool(path: databaseURL.path)
            print("GRDBManager: Database opened and migrated at \(databaseURL.path)")
        } catch {
            print("GRDBManager: Error opening or migrating database: \(error)")
        }
    }
    
    public func migrateDatabase() {
        do {
            try migrator.migrate(dbPool)
            print("GRDBManager: Database migrated successfully.")
        } catch {
            print("GRDBManager: Error migrating database: \(error)")
        }
    }

    // MARK: - Database Migrations
    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        
        // Only Debug builds may recreate the database when the schema changes.
        // In Release, a schema mismatch must fail instead of wiping the user's logs.
        #if DEBUG
        migrator.eraseDatabaseOnSchemaChange = true
        #endif

        migrator.registerMigration("createLogEntriesTable") { db in
            try db.create(table: LogEntry.databaseTableName, ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey(LogEntry.Columns.id.name)
                
                t.column(LogEntry.Columns.timestamp.name, .datetime).notNull()
                t.column(LogEntry.Columns.method.name, .text).notNull()
                t.column(LogEntry.Columns.url.name, .text).notNull()
                t.column(LogEntry.Columns.host.name, .text).notNull()
                t.column(LogEntry.Columns.path.name, .text)
                t.column(LogEntry.Columns.queryParams.name, .text)
                t.column(LogEntry.Columns.requestSize.name, .integer).notNull()
                t.column(LogEntry.Columns.responseSize.name, .integer).notNull()
                t.column(LogEntry.Columns.statusCode.name, .integer).notNull()
                t.column(LogEntry.Columns.latency.name, .double).notNull()
                t.column(LogEntry.Columns.requestHeaders.name, .text)
                t.column(LogEntry.Columns.responseHeaders.name, .text)
                t.column(LogEntry.Columns.requestBodyContent.name, .blob)
                t.column(LogEntry.Columns.responseBodyContent.name, .blob)
                t.column(LogEntry.Columns.trafficCategory.name, .text).notNull().collate(.nocase)
            }
        }
        
        migrator.registerMigration("addIndexesToLogEntries") { db in
            try db.execute(sql: """
                   CREATE UNIQUE INDEX IF NOT EXISTS idx_logEntries_timestamp_id ON log_entries (timestamp DESC, id DESC);
               """)
            
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_log_entries_url ON log_entries (url);
                CREATE INDEX IF NOT EXISTS idx_log_entries_host ON log_entries (host);
                CREATE INDEX IF NOT EXISTS idx_log_entries_path ON log_entries (path);
                CREATE INDEX IF NOT EXISTS idx_log_entries_method ON log_entries (method);
                CREATE INDEX IF NOT EXISTS idx_log_entries_statusCode ON log_entries (statusCode);
                CREATE INDEX IF NOT EXISTS idx_log_entries_latency ON log_entries (latency);
                CREATE INDEX IF NOT EXISTS idx_log_entries_queryParams ON log_entries (queryParams);
                CREATE INDEX IF NOT EXISTS idx_log_entries_requestSize ON log_entries (requestSize);
                CREATE INDEX IF NOT EXISTS idx_log_entries_responseSize ON log_entries (responseSize);
            """)
        }
        
        return migrator
    }

    // MARK: - Database Operations
    
    public func insertLogEntry(log: LogEntry) {
        var savedLog = log
        do {
            try dbPool.write { db in
                try savedLog.save(db)
            }

            DispatchQueue.main.async { [savedLog] in
                NotificationCenter.default.post(
                    name: .GRDBSavedNewLog,
                    object: nil,
                    userInfo: [NotificationKeys.newLogEntry: savedLog]
                )
            }
        } catch {
            print("Error saving log entry: \(error)")
        }
    }

    public func insertLogEntryAsync(_ log: LogEntry) async throws -> LogEntry {
        var savedLog = log
        try await dbPool.write { db in
            try savedLog.save(db)
        }
        await MainActor.run {
            NotificationCenter.default.post(
                name: .GRDBSavedNewLog,
                object: nil,
                userInfo: [NotificationKeys.newLogEntry: savedLog]
            )
        }
        return savedLog
    }

    public func fetchLogEntries(limit: Int = 100, offset: Int = 0) async -> [LogEntry] {
        do {
            return try await dbPool.read { db in
                try LogEntry
                    .order(LogEntry.Columns.timestamp.desc) // Vẫn dùng Columns cho order/filter
                    .limit(limit, offset: offset)
                    .fetchAll(db)
            }
        } catch {
            print("GRDBManager: Error fetching log entries: \(error)")
            return []
        }
    }
    
    public func fetchAllLogs() async throws -> [LogEntry] {
        return try await dbPool.read { db in
            try LogEntry.order(LogEntry.Columns.timestamp.desc).fetchAll(db)
        }
    }
    
    public func fetchLog(by id: Int64) async throws -> LogEntry? {
        return try await dbPool.read { db in
            try LogEntry.filter(LogEntry.Columns.id == id).fetchOne(db)
        }
    }

    public func filterLogs(searchText: String) async throws -> [LogEntry] {
        return try await dbPool.read { db in
            var query = LogEntry.order(LogEntry.Columns.timestamp.desc).asRequest(of: LogEntry.self)

            if !searchText.isEmpty {
                let pattern = "%" + searchText.lowercased() + "%"
                query = query.filter(
                    LogEntry.Columns.url.like(pattern) ||
                    LogEntry.Columns.host.like(pattern) ||
                    LogEntry.Columns.method.like(pattern) ||
                    LogEntry.Columns.statusCode.like(pattern) // Coi statusCode là text để tìm kiếm
                )
            }
            return try query.fetchAll(db)
        }
    }
    
    /// Adds the list filters to a query. The search text is a substring match on
    /// url, host, method and status code. The host is an exact match. The method and
    /// status chips come from LogFilterSQL. All of them apply together.
    private func applyLogFilters(
        to query: QueryInterfaceRequest<LogEntry>,
        searchText: String,
        host: String?,
        filter: LogQueryFilter
    ) -> QueryInterfaceRequest<LogEntry> {
        var query = query
        if !searchText.isEmpty {
            let pattern = "%" + searchText.lowercased() + "%"
            query = query.filter(
                LogEntry.Columns.url.like(pattern) ||
                LogEntry.Columns.host.like(pattern) ||
                LogEntry.Columns.method.like(pattern) ||
                LogEntry.Columns.statusCode.like(pattern)
            )
        }
        if let host {
            query = query.filter(LogEntry.Columns.host == host)
        }
        if let clause = LogFilterSQL.clause(for: filter) {
            query = query.filter(sql: clause.sql, arguments: clause.statementArguments)
        }
        return query
    }

    public func fetchLogs(
        limit: Int,
        offset: Int,
        searchText: String,
        host: String? = nil,
        filter: LogQueryFilter = .none,
        sort: LogSortOrder = .newestFirst
    ) async throws -> [LogEntry] {
        return try await dbPool.read { db in
            let query = self.applyLogFilters(
                to: LogEntry.all().order(self.orderings(for: sort)),
                searchText: searchText,
                host: host,
                filter: filter
            )
            return try query.limit(limit, offset: offset).fetchAll(db)
        }
    }

    /// ORDER BY terms for a sort. Each sort key maps to a fixed column, so the SQL never
    /// contains text from the UI. Text columns compare without case. The id comes last,
    /// in the same direction, so rows with equal values keep a fixed order between pages.
    private func orderings(for sort: LogSortOrder) -> [SQLOrdering] {
        let expression: SQLExpression
        switch sort.key {
        case .time: expression = LogEntry.Columns.timestamp.sqlExpression
        case .method: expression = LogEntry.Columns.method.collating(.nocase)
        case .status: expression = LogEntry.Columns.statusCode.sqlExpression
        case .host: expression = LogEntry.Columns.host.collating(.nocase)
        case .path: expression = LogEntry.Columns.path.collating(.nocase)
        case .latency: expression = LogEntry.Columns.latency.sqlExpression
        case .requestSize: expression = LogEntry.Columns.requestSize.sqlExpression
        case .responseSize: expression = LogEntry.Columns.responseSize.sqlExpression
        }
        if sort.ascending {
            return [expression.asc, LogEntry.Columns.id.asc]
        }
        return [expression.desc, LogEntry.Columns.id.desc]
    }

    public func fetchLogsCount(searchText: String, host: String? = nil, filter: LogQueryFilter = .none) async throws -> Int {
        return try await dbPool.read { db in
            let query = self.applyLogFilters(to: LogEntry.all(), searchText: searchText, host: host, filter: filter)
            return try query.fetchCount(db)
        }
    }

    /// Totals over all stored logs, done in one SQL query so no rows or bodies are loaded.
    public func fetchLogSummary() async throws -> (
        total: Int, success: Int, redirect: Int, clientError: Int, serverError: Int, averageLatency: Double
    ) {
        return try await dbPool.read { db in
            let sql = """
                SELECT
                    COUNT(*) AS total,
                    COALESCE(SUM(statusCode BETWEEN 200 AND 299), 0) AS success,
                    COALESCE(SUM(statusCode BETWEEN 300 AND 399), 0) AS redirect,
                    COALESCE(SUM(statusCode BETWEEN 400 AND 499), 0) AS clientError,
                    COALESCE(SUM(statusCode BETWEEN 500 AND 599), 0) AS serverError,
                    COALESCE(AVG(latency), 0) AS averageLatency
                FROM \(LogEntry.databaseTableName)
                """
            guard let row = try Row.fetchOne(db, sql: sql) else {
                return (0, 0, 0, 0, 0, 0)
            }
            return (
                row["total"], row["success"], row["redirect"],
                row["clientError"], row["serverError"], row["averageLatency"]
            )
        }
    }

    /// The hosts with the most logs, most first. Ties are sorted by host name.
    public func fetchTopHosts(limit: Int) async throws -> [(host: String, count: Int)] {
        return try await dbPool.read { db in
            let sql = """
                SELECT host, COUNT(*) AS count
                FROM \(LogEntry.databaseTableName)
                WHERE host IS NOT NULL AND host != ''
                GROUP BY host
                ORDER BY count DESC, host ASC
                LIMIT ?
                """
            return try Row.fetchAll(db, sql: sql, arguments: [limit]).map { row in
                (host: row["host"], count: row["count"])
            }
        }
    }
    
    public func deleteOldLogs(before date: Date) async throws {
        _ = try await dbPool.write { db in
            try LogEntry.filter(LogEntry.Columns.timestamp < date).deleteAll(db)
        }
        print("GRDBManager: Deleted logs older than \(date).")
    }


    public func deleteAllLogEntries() async {
       do {
           _ = try await dbPool.write { db in
               try LogEntry.deleteAll(db)
           }
           NotificationCenter.default.post(name: .GRDBDidUpdate, object: nil)
       } catch {
           print("Error deleting all log entries: \(error)")
       }
    }
}
