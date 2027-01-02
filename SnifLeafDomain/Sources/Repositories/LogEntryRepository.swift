//
//  LogEntryRepository.swift
//  SnifLeafDomain
//
//  Repository protocol for log entry persistence.
//

import Foundation

/// Cursor for keyset pagination on time-ordered log lists.
public struct LogPageCursor: Equatable, Sendable {
    public let timestamp: Date
    public let id: Int64

    public init(timestamp: Date, id: Int64) {
        self.timestamp = timestamp
        self.id = id
    }
}

public protocol LogEntryRepository: AnyObject {
    /// Loads one page of summary rows (without large bodies) in the given sort order.
    func fetchLogs(
        limit: Int,
        offset: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> [LogEntry]

    /// Loads one page using keyset pagination when sorting by time, or falls back to offset.
    func fetchLogs(
        limit: Int,
        cursor: LogPageCursor?,
        offset: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> [LogEntry]

    /// Loads one full log entry including request and response bodies.
    func fetchLog(by id: Int64) async throws -> LogEntry?

    /// Loads full log entries (with bodies) for a list of IDs, preserving order when possible.
    func fetchLogs(ids: [Int64]) async throws -> [LogEntry]

    /// Counts logs with the same filters as fetchLogs.
    func fetchLogsCount(searchText: String, host: String?, filter: LogQueryFilter) async throws -> Int

    /// Totals over all stored logs, computed in the database.
    func fetchLogSummary() async throws -> LogSummary

    /// The hosts with the most stored logs, most first.
    func fetchTopHosts(limit: Int) async throws -> [HostLogCount]

    /// The source apps with the most stored logs, most first.
    func fetchTopProcesses(limit: Int) async throws -> [ProcessLogCount]

    func insert(_ log: LogEntry) async throws
    func insertBatch(_ logs: [LogEntry]) async throws

    /// Deletes logs by ID and returns the removed full entries so the caller can support undo.
    func deleteLogs(ids: [Int64]) async throws -> [LogEntry]

    /// Restores previously deleted entries back into storage.
    func restoreLogs(_ logs: [LogEntry]) async throws

    func deleteAllLogEntries() async throws

    /// Removes logs older than maxAgeDays or beyond maxRowCount. Returns how many rows were removed.
    func applyRetention(maxAgeDays: Int, maxRowCount: Int) async throws -> Int

    /// Saves a local-only unredacted copy for one log entry.
    func saveOriginal(_ original: LogEntryOriginal) async throws

    /// Fetches the local-only unredacted copy for one log entry, if present.
    func fetchOriginal(for logId: Int64) async throws -> LogEntryOriginal?

    /// Deletes all local-only unredacted copies while keeping masked logs intact.
    func deleteAllOriginals() async throws -> Int
}

public extension LogEntryRepository {
    func fetchLogs(
        limit: Int,
        cursor: LogPageCursor?,
        offset: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> [LogEntry] {
        try await fetchLogs(limit: limit, offset: offset, searchText: searchText, host: host, filter: filter, sort: sort)
    }

    func fetchLog(by id: Int64) async throws -> LogEntry? { nil }
    func fetchLogs(ids: [Int64]) async throws -> [LogEntry] { [] }
    func insertBatch(_ logs: [LogEntry]) async throws {
        for log in logs { try await insert(log) }
    }
    func deleteLogs(ids: [Int64]) async throws -> [LogEntry] { [] }
    func restoreLogs(_ logs: [LogEntry]) async throws {}
    func applyRetention(maxAgeDays: Int, maxRowCount: Int) async throws -> Int { 0 }
    func saveOriginal(_ original: LogEntryOriginal) async throws {}
    func fetchOriginal(for logId: Int64) async throws -> LogEntryOriginal? { nil }
    func deleteAllOriginals() async throws -> Int { 0 }
    func fetchTopProcesses(limit: Int) async throws -> [ProcessLogCount] { [] }

    func fetchLogs(limit: Int, offset: Int, searchText: String, host: String?, sort: LogSortOrder) async throws -> [LogEntry] {
        try await fetchLogs(limit: limit, offset: offset, searchText: searchText, host: host, filter: .none, sort: sort)
    }

    func fetchLogsCount(searchText: String, host: String?) async throws -> Int {
        try await fetchLogsCount(searchText: searchText, host: host, filter: .none)
    }

    func fetchLogs(limit: Int, offset: Int, searchText: String, host: String?) async throws -> [LogEntry] {
        try await fetchLogs(limit: limit, offset: offset, searchText: searchText, host: host, sort: .newestFirst)
    }

    func fetchLogs(limit: Int, offset: Int, searchText: String) async throws -> [LogEntry] {
        try await fetchLogs(limit: limit, offset: offset, searchText: searchText, host: nil, sort: .newestFirst)
    }

    func fetchLogsCount(searchText: String) async throws -> Int {
        try await fetchLogsCount(searchText: searchText, host: nil)
    }
}

/// The fields the log list can be sorted by. Each case maps to one known column in the
/// database, so no text from the UI ever goes into the SQL.
public enum LogSortKey: String, CaseIterable, Sendable {
    case time
    case method
    case status
    case processName
    case host
    case path
    case latency
    case requestSize
    case responseSize
}

/// A sort field and a direction. Rows with the same value are ordered by id in the same
/// direction, so the order is always the same and pages never overlap or skip rows.
public struct LogSortOrder: Equatable, Sendable {
    public var key: LogSortKey
    public var ascending: Bool

    public init(key: LogSortKey, ascending: Bool) {
        self.key = key
        self.ascending = ascending
    }

    /// The default order: newest first.
    public static let newestFirst = LogSortOrder(key: .time, ascending: false)
}

/// Request counts by status class and the average latency over all stored logs.
public struct LogSummary: Equatable {
    public var totalCount: Int
    public var successCount: Int
    public var redirectCount: Int
    public var clientErrorCount: Int
    public var serverErrorCount: Int
    /// Mean latency in seconds. Zero when there are no logs.
    public var averageLatency: Double

    public init(
        totalCount: Int = 0,
        successCount: Int = 0,
        redirectCount: Int = 0,
        clientErrorCount: Int = 0,
        serverErrorCount: Int = 0,
        averageLatency: Double = 0
    ) {
        self.totalCount = totalCount
        self.successCount = successCount
        self.redirectCount = redirectCount
        self.clientErrorCount = clientErrorCount
        self.serverErrorCount = serverErrorCount
        self.averageLatency = averageLatency
    }

    public static let empty = LogSummary()
}

/// How many stored logs one host has.
public struct HostLogCount: Equatable, Identifiable {
    public let host: String
    public let count: Int

    public var id: String { host }

    public init(host: String, count: Int) {
        self.host = host
        self.count = count
    }
}

/// How many stored logs one source app or process has.
public struct ProcessLogCount: Equatable, Identifiable, Sendable {
    public let processName: String
    public let count: Int

    public var id: String { processName }

    public init(processName: String, count: Int) {
        self.processName = processName
        self.count = count
    }
}
