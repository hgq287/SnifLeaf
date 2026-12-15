//
//  GRDBLogEntryRepository.swift
//  SnifLeafCore
//

import Foundation
import SnifLeafDomain

public final class GRDBLogEntryRepository: LogEntryRepository, LogEntryWriter {
    private let manager: GRDBManager

    /// Called after a log is successfully inserted (e.g. for UI subscription).
    public var onLogInserted: ((SnifLeafDomain.LogEntry) -> Void)?

    public init(manager: GRDBManager) {
        self.manager = manager
    }

    public func fetchLogs(limit: Int, offset: Int, searchText: String, host: String?, filter: LogQueryFilter, sort: LogSortOrder) async throws -> [SnifLeafDomain.LogEntry] {
        let coreLogs = try await manager.fetchLogs(limit: limit, offset: offset, searchText: searchText, host: host, filter: filter, sort: sort)
        return coreLogs.map { $0.toDomain() }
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

    public func fetchTopHosts(limit: Int) async throws -> [HostLogCount] {
        try await manager.fetchTopHosts(limit: limit).map { HostLogCount(host: $0.host, count: $0.count) }
    }

    public func insert(_ log: SnifLeafDomain.LogEntry) async throws {
        let coreLog = LogEntry(from: log)
        // save() fills in the auto-incremented id. Publish that saved row,
        // otherwise every live log keeps id nil and the list treats later logs as duplicates.
        let savedLog = try await manager.insertLogEntryAsync(coreLog)
        onLogInserted?(savedLog.toDomain())
    }

    public func deleteAllLogEntries() async throws {
        await manager.deleteAllLogEntries()
    }

    public func append(_ log: SnifLeafDomain.LogEntry) async throws {
        try await insert(log)
    }

    public func appendBatch(_ logs: [SnifLeafDomain.LogEntry]) async throws {
        for log in logs {
            try await append(log)
        }
    }
}
