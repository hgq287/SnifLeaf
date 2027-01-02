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

public enum DatabaseError: LocalizedError {
    case notOpen(String)

    public var errorDescription: String? {
        switch self {
        case .notOpen(let reason):
            return reason
        }
    }
}

public class GRDBManager: ObservableObject {
    public static let shared = GRDBManager()

    public var dbPool: DatabasePool!
    public private(set) var databaseURL: URL?
    public private(set) var isReadOnly: Bool = false
    @Published public private(set) var startupError: String?

    /// Columns needed for list rows, excluding large request and response bodies.
    static let listColumns: [Column] = [
        LogEntry.Columns.id,
        LogEntry.Columns.timestamp,
        LogEntry.Columns.method,
        LogEntry.Columns.url,
        LogEntry.Columns.host,
        LogEntry.Columns.path,
        LogEntry.Columns.queryParams,
        LogEntry.Columns.requestSize,
        LogEntry.Columns.responseSize,
        LogEntry.Columns.statusCode,
        LogEntry.Columns.latency,
        LogEntry.Columns.requestHeaders,
        LogEntry.Columns.responseHeaders,
        LogEntry.Columns.trafficCategory,
        LogEntry.Columns.processName,
        LogEntry.Columns.processId,
        LogEntry.Columns.secretFindingsCount,
        LogEntry.Columns.secretFindingsJSON,
    ]

    private init() {}

    public func openDatabase(databaseURL: URL, readOnly: Bool = false) {
        self.databaseURL = databaseURL
        self.isReadOnly = readOnly
        do {
            if !readOnly {
                let folder = databaseURL.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            var config = Configuration()
            config.readonly = readOnly
            dbPool = try DatabasePool(path: databaseURL.path, configuration: config)
            startupError = nil
        } catch {
            let message = "Could not open database at \(databaseURL.path): \(error.localizedDescription)"
            startupError = message
            print("GRDBManager: \(message)")
        }
    }

    @discardableResult
    public func migrateDatabase() -> Error? {
        if isReadOnly {
            return nil
        }
        guard let dbPool else {
            let message = startupError ?? "Database is not open."
            startupError = message
            return DatabaseError.notOpen(message)
        }
        do {
            try migrator.migrate(dbPool)
            startupError = nil
            return nil
        } catch {
            let message = "Database migration failed: \(error.localizedDescription)"
            startupError = message
            print("GRDBManager: \(message)")
            return error
        }
    }

    private func requirePool() throws -> DatabasePool {
        guard let dbPool else {
            throw DatabaseError.notOpen(startupError ?? "Database is not open.")
        }
        return dbPool
    }

    // MARK: - Database Migrations

    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        // Never erase the user's database on schema change.
        // The Rust store owns schema migrations; GRDB only migrates in fallback mode.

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

        migrator.registerMigration("addNocaseSortIndexes") { db in
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_log_entries_host_nocase_id ON log_entries (host COLLATE NOCASE, id);
                CREATE INDEX IF NOT EXISTS idx_log_entries_path_nocase_id ON log_entries (path COLLATE NOCASE, id);
                CREATE INDEX IF NOT EXISTS idx_log_entries_method_nocase_id ON log_entries (method COLLATE NOCASE, id);
                CREATE INDEX IF NOT EXISTS idx_log_entries_status_timestamp_id ON log_entries (statusCode, timestamp DESC, id DESC);
            """)
        }

        migrator.registerMigration("addProcessAttributionToLogEntries") { db in
            try db.alter(table: LogEntry.databaseTableName) { t in
                t.add(column: LogEntry.Columns.processName.name, .text)
                t.add(column: LogEntry.Columns.processId.name, .integer)
            }
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_log_entries_processName_nocase_id ON log_entries (processName COLLATE NOCASE, id);
            """)
        }

        migrator.registerMigration("addSecretFindingsToLogEntries") { db in
            try db.alter(table: LogEntry.databaseTableName) { t in
                t.add(column: LogEntry.Columns.secretFindingsCount.name, .integer).notNull().defaults(to: 0)
                t.add(column: LogEntry.Columns.secretFindingsJSON.name, .text)
            }
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_log_entries_secretFindingsCount_timestamp_id ON log_entries (secretFindingsCount, timestamp DESC, id DESC);
            """)
        }

        migrator.registerMigration("normalizeCanonicalLogEntryColumns") { db in
            let columns = Set(try db.columns(in: LogEntry.databaseTableName).map(\.name))
            let renames: [(legacy: String, canonical: String)] = [
                ("requestHeaders", LogEntry.Columns.requestHeaders.name),
                ("responseHeaders", LogEntry.Columns.responseHeaders.name),
                ("requestBodyContent", LogEntry.Columns.requestBodyContent.name),
                ("responseBodyContent", LogEntry.Columns.responseBodyContent.name),
                ("trafficCategory", LogEntry.Columns.trafficCategory.name),
            ]
            for pair in renames where columns.contains(pair.legacy) && !columns.contains(pair.canonical) {
                try db.execute(
                    sql: "ALTER TABLE \(LogEntry.databaseTableName) RENAME COLUMN \"\(pair.legacy)\" TO \"\(pair.canonical)\""
                )
            }
        }

        return migrator
    }

    // MARK: - Database Operations

    public func insertLogEntry(log: LogEntry) {
        guard let dbPool else { return }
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
        let pool = try requirePool()
        var savedLog = log
        try await pool.write { db in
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

    /// Writes a batch of log entries inside a single SQLite transaction.
    public func insertLogEntriesBatch(_ logs: [LogEntry]) async throws -> [LogEntry] {
        guard !logs.isEmpty else { return [] }
        let pool = try requirePool()
        let savedLogs: [LogEntry] = try await pool.write { db in
            var result: [LogEntry] = []
            result.reserveCapacity(logs.count)
            for log in logs {
                var copy = log
                try copy.save(db)
                result.append(copy)
            }
            return result
        }
        await MainActor.run {
            for saved in savedLogs {
                NotificationCenter.default.post(
                    name: .GRDBSavedNewLog,
                    object: nil,
                    userInfo: [NotificationKeys.newLogEntry: saved]
                )
            }
        }
        return savedLogs
    }

    public func fetchLogEntries(limit: Int = 100, offset: Int = 0) async -> [LogEntry] {
        guard let dbPool else { return [] }
        do {
            return try await dbPool.read { db in
                try LogEntry
                    .select(Self.listColumns)
                    .order(LogEntry.Columns.timestamp.desc, LogEntry.Columns.id.desc)
                    .limit(limit, offset: offset)
                    .fetchAll(db)
            }
        } catch {
            print("GRDBManager: Error fetching log entries: \(error)")
            return []
        }
    }

    public func fetchAllLogs() async throws -> [LogEntry] {
        let pool = try requirePool()
        return try await pool.read { db in
            try LogEntry.order(LogEntry.Columns.timestamp.desc, LogEntry.Columns.id.desc).fetchAll(db)
        }
    }

    public func fetchLog(by id: Int64) async throws -> LogEntry? {
        let pool = try requirePool()
        return try await pool.read { db in
            try LogEntry.filter(LogEntry.Columns.id == id).fetchOne(db)
        }
    }

    public func fetchLogs(ids: [Int64]) async throws -> [LogEntry] {
        guard !ids.isEmpty else { return [] }
        let pool = try requirePool()
        let rows = try await pool.read { db in
            try LogEntry.filter(ids.contains(LogEntry.Columns.id)).fetchAll(db)
        }
        let byID = Dictionary(uniqueKeysWithValues: rows.compactMap { row in row.id.map { ($0, row) } })
        return ids.compactMap { byID[$0] }
    }

    public func filterLogs(searchText: String) async throws -> [LogEntry] {
        let pool = try requirePool()
        return try await pool.read { db in
            var query = LogEntry
                .select(Self.listColumns)
                .order(LogEntry.Columns.timestamp.desc, LogEntry.Columns.id.desc)
                .asRequest(of: LogEntry.self)

            if !searchText.isEmpty {
                let pattern = "%" + searchText.lowercased() + "%"
                query = query.filter(
                    LogEntry.Columns.url.like(pattern) ||
                    LogEntry.Columns.host.like(pattern) ||
                    LogEntry.Columns.method.like(pattern) ||
                    LogEntry.Columns.statusCode.like(pattern) ||
                    LogEntry.Columns.processName.like(pattern)
                )
            }
            return try query.fetchAll(db)
        }
    }

    private func applyLogFilters(
        to query: QueryInterfaceRequest<LogEntry>,
        searchText: String,
        host: String?,
        filter: LogQueryFilter
    ) -> QueryInterfaceRequest<LogEntry> {
        var query = query
        if !searchText.isEmpty {
            let pattern = "%" + searchText.lowercased() + "%"
            if filter.searchBodies {
                query = query.filter(
                    sql: """
                    (url LIKE ? OR host LIKE ? OR method LIKE ? OR statusCode LIKE ? OR processName LIKE ? OR CAST(request_body_content AS TEXT) LIKE ? OR CAST(response_body_content AS TEXT) LIKE ?)
                    """,
                    arguments: [pattern, pattern, pattern, pattern, pattern, pattern, pattern]
                )
            } else {
                query = query.filter(
                    LogEntry.Columns.url.like(pattern) ||
                    LogEntry.Columns.host.like(pattern) ||
                    LogEntry.Columns.method.like(pattern) ||
                    LogEntry.Columns.statusCode.like(pattern) ||
                    LogEntry.Columns.processName.like(pattern)
                )
            }
        }
        if let host {
            query = query.filter(LogEntry.Columns.host == host)
        }
        if let clause = LogFilterSQL.clause(for: filter) {
            query = query.filter(sql: clause.sql, arguments: clause.statementArguments)
        }
        return query
    }

    /// Loads one page of list rows (excluding large body blobs).
    /// When sorting by time and a cursor is provided, uses keyset pagination instead of OFFSET.
    public func fetchLogs(
        limit: Int,
        offset: Int,
        searchText: String,
        host: String? = nil,
        filter: LogQueryFilter = .none,
        sort: LogSortOrder = .newestFirst,
        cursor: LogPageCursor? = nil
    ) async throws -> [LogEntry] {
        let pool = try requirePool()
        return try await pool.read { db in
            var query = self.applyLogFilters(
                to: LogEntry.select(Self.listColumns).order(self.orderings(for: sort)),
                searchText: searchText,
                host: host,
                filter: filter
            )

            if sort.key == .time, let cursor {
                if sort.ascending {
                    query = query.filter(
                        LogEntry.Columns.timestamp > cursor.timestamp ||
                        (LogEntry.Columns.timestamp == cursor.timestamp && LogEntry.Columns.id > cursor.id)
                    )
                } else {
                    query = query.filter(
                        LogEntry.Columns.timestamp < cursor.timestamp ||
                        (LogEntry.Columns.timestamp == cursor.timestamp && LogEntry.Columns.id < cursor.id)
                    )
                }
                return try query.limit(limit).fetchAll(db)
            }

            return try query.limit(limit, offset: offset).fetchAll(db)
        }
    }

    private func orderings(for sort: LogSortOrder) -> [SQLOrdering] {
        let expression: SQLExpression
        switch sort.key {
        case .time: expression = LogEntry.Columns.timestamp.sqlExpression
        case .method: expression = LogEntry.Columns.method.collating(.nocase)
        case .status: expression = LogEntry.Columns.statusCode.sqlExpression
        case .processName: expression = LogEntry.Columns.processName.collating(.nocase)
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
        let pool = try requirePool()
        return try await pool.read { db in
            let query = self.applyLogFilters(to: LogEntry.all(), searchText: searchText, host: host, filter: filter)
            return try query.fetchCount(db)
        }
    }

    public func fetchLogSummary() async throws -> (
        total: Int, success: Int, redirect: Int, clientError: Int, serverError: Int, averageLatency: Double
    ) {
        let pool = try requirePool()
        return try await pool.read { db in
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

    public func fetchTopProcesses(limit: Int) async throws -> [(processName: String, count: Int)] {
        let pool = try requirePool()
        return try await pool.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT processName, COUNT(*) AS logCount
                FROM \(LogEntry.databaseTableName)
                WHERE processName IS NOT NULL AND TRIM(processName) != ''
                GROUP BY processName COLLATE NOCASE
                ORDER BY logCount DESC, processName COLLATE NOCASE ASC
                LIMIT ?
                """,
                arguments: [limit]
            )
            return rows.compactMap { row -> (processName: String, count: Int)? in
                guard let name: String = row["processName"] else { return nil }
                let count: Int = row["logCount"]
                return (processName: name, count: count)
            }
        }
    }

    public func fetchTopHosts(limit: Int) async throws -> [(host: String, count: Int)] {
        let pool = try requirePool()
        return try await pool.read { db in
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

    /// Deletes rows by ID in one transaction and returns the removed full entries for undo.
    public func deleteLogEntries(ids: [Int64]) async throws -> [LogEntry] {
        guard !ids.isEmpty else { return [] }
        let pool = try requirePool()
        let removed: [LogEntry] = try await pool.write { db in
            let rows = try LogEntry.filter(ids.contains(LogEntry.Columns.id)).fetchAll(db)
            _ = try LogEntry.filter(ids.contains(LogEntry.Columns.id)).deleteAll(db)
            return rows
        }
        await MainActor.run {
            NotificationCenter.default.post(name: .GRDBDidUpdate, object: nil)
        }
        return removed
    }

    /// Re-inserts previously deleted rows in one transaction.
    public func restoreLogEntries(_ logs: [LogEntry]) async throws {
        guard !logs.isEmpty else { return }
        let pool = try requirePool()
        try await pool.write { db in
            for log in logs {
                var copy = log
                try copy.save(db)
            }
        }
        await MainActor.run {
            NotificationCenter.default.post(name: .GRDBDidUpdate, object: nil)
        }
    }

    public func deleteOldLogs(before date: Date) async throws -> Int {
        let pool = try requirePool()
        let deleted = try await pool.write { db in
            try LogEntry.filter(LogEntry.Columns.timestamp < date).deleteAll(db)
        }
        if deleted > 0 {
            await MainActor.run {
                NotificationCenter.default.post(name: .GRDBDidUpdate, object: nil)
            }
        }
        return deleted
    }

    /// Deletes logs older than maxAgeDays and trims oldest rows beyond maxRowCount.
    public func applyRetention(maxAgeDays: Int, maxRowCount: Int, now: Date = Date()) async throws -> Int {
        let pool = try requirePool()
        let totalDeleted: Int = try await pool.write { db in
            var removed = 0
            if maxAgeDays > 0 {
                let cutoff = now.addingTimeInterval(TimeInterval(-maxAgeDays) * 86_400)
                removed += try LogEntry.filter(LogEntry.Columns.timestamp < cutoff).deleteAll(db)
            }
            if maxRowCount > 0 {
                let count = try LogEntry.fetchCount(db)
                let excess = count - maxRowCount
                if excess > 0 {
                    try db.execute(
                        sql: """
                        DELETE FROM \(LogEntry.databaseTableName)
                        WHERE id IN (
                            SELECT id FROM \(LogEntry.databaseTableName)
                            ORDER BY timestamp ASC, id ASC
                            LIMIT ?
                        )
                        """,
                        arguments: [excess]
                    )
                    removed += excess
                }
            }
            return removed
        }
        if totalDeleted > 0 {
            await MainActor.run {
                NotificationCenter.default.post(name: .GRDBDidUpdate, object: nil)
            }
        }
        return totalDeleted
    }

    public func deleteAllLogEntries() async {
        guard let dbPool else { return }
        do {
            _ = try await dbPool.write { db in
                try LogEntry.deleteAll(db)
            }
            await MainActor.run {
                NotificationCenter.default.post(name: .GRDBDidUpdate, object: nil)
            }
        } catch {
            print("Error deleting all log entries: \(error)")
        }
    }
}
