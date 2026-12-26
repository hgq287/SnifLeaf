//
//  GRDBLogEntryRepository.swift
//  SnifLeafCore
//
//  GRDB implementation of SnifLeafDomain.LogEntryRepository and LogEntryWriter.
//

import Foundation
import SnifLeafDomain

public final class GRDBLogEntryRepository: LogEntryRepository, LogEntryWriter {
    private let manager: GRDBManager
    public var onLogInserted: ((SnifLeafDomain.LogEntry) -> Void)?

    public init(manager: GRDBManager = .shared) {
        self.manager = manager
    }

    public func fetchLogs(
        limit: Int,
        offset: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> [SnifLeafDomain.LogEntry] {
        let coreLogs = try await manager.fetchLogs(
            limit: limit,
            offset: offset,
            searchText: searchText,
            host: host,
            filter: filter,
            sort: sort,
            cursor: nil
        )
        return coreLogs.map { $0.toDomain() }
    }

    public func fetchLogs(
        limit: Int,
        cursor: LogPageCursor?,
        offset: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> [SnifLeafDomain.LogEntry] {
        let coreLogs = try await manager.fetchLogs(
            limit: limit,
            offset: offset,
            searchText: searchText,
            host: host,
            filter: filter,
            sort: sort,
            cursor: cursor
        )
        return coreLogs.map { $0.toDomain() }
    }

    public func fetchLog(by id: Int64) async throws -> SnifLeafDomain.LogEntry? {
        try await manager.fetchLog(by: id)?.toDomain()
    }

    public func fetchLogs(ids: [Int64]) async throws -> [SnifLeafDomain.LogEntry] {
        try await manager.fetchLogs(ids: ids).map { $0.toDomain() }
    }

    public func fetchLogsCount(searchText: String, host: String?, filter: LogQueryFilter) async throws -> Int {
        try await manager.fetchLogsCount(searchText: searchText, host: host, filter: filter)
    }

    public func fetchLogSummary() async throws -> LogSummary {
        let row = try await manager.fetchLogSummary()
        return LogSummary(
            totalCount: row.total,
            successCount: row.success,
            redirectCount: row.redirect,
            clientErrorCount: row.clientError,
            serverErrorCount: row.serverError,
            averageLatency: row.averageLatency
        )
    }

    public func fetchTopProcesses(limit: Int) async throws -> [ProcessLogCount] {
        try await manager.fetchTopProcesses(limit: limit).map {
            ProcessLogCount(processName: $0.processName, count: $0.count)
        }
    }

    public func fetchTopHosts(limit: Int) async throws -> [HostLogCount] {
        try await manager.fetchTopHosts(limit: limit).map { HostLogCount(host: $0.host, count: $0.count) }
    }

    public func insert(_ log: SnifLeafDomain.LogEntry) async throws {
        let coreLog = LogEntry(from: log)
        let savedLog = try await manager.insertLogEntryAsync(coreLog)
        onLogInserted?(savedLog.toDomain())
    }

    public func insertBatch(_ logs: [SnifLeafDomain.LogEntry]) async throws {
        guard !logs.isEmpty else { return }
        let coreLogs = logs.map { LogEntry(from: $0) }
        let savedLogs = try await manager.insertLogEntriesBatch(coreLogs)
        for saved in savedLogs {
            onLogInserted?(saved.toDomain())
        }
    }

    public func deleteLogs(ids: [Int64]) async throws -> [SnifLeafDomain.LogEntry] {
        try await manager.deleteLogEntries(ids: ids).map { $0.toDomain() }
    }

    public func restoreLogs(_ logs: [SnifLeafDomain.LogEntry]) async throws {
        try await manager.restoreLogEntries(logs.map { LogEntry(from: $0) })
    }

    public func deleteAllLogEntries() async throws {
        await manager.deleteAllLogEntries()
    }

    public func applyRetention(maxAgeDays: Int, maxRowCount: Int) async throws -> Int {
        try await manager.applyRetention(maxAgeDays: maxAgeDays, maxRowCount: maxRowCount)
    }

    public func append(_ log: SnifLeafDomain.LogEntry) async throws {
        try await insert(log)
    }

    public func appendBatch(_ logs: [SnifLeafDomain.LogEntry]) async throws {
        try await insertBatch(logs)
    }
}
