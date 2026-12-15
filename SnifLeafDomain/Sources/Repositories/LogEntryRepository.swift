//
//  LogEntryRepository.swift
//  SnifLeafDomain
//
//  Port: repository protocol for log entry persistence.
//

import Foundation

public protocol LogEntryRepository: AnyObject {
    /// Loads one page of logs in the given sort order.
    /// `searchText` is a substring match. `host`, when set, keeps only logs whose host is exactly that value.
    /// `filter` holds the method and status chips. All filters apply together.
    /// The sort is done in the database, so pages stay correct across all rows.
    func fetchLogs(limit: Int, offset: Int, searchText: String, host: String?, filter: LogQueryFilter, sort: LogSortOrder) async throws -> [LogEntry]
    /// Counts logs with the same filters as `fetchLogs`.
    func fetchLogsCount(searchText: String, host: String?, filter: LogQueryFilter) async throws -> Int
    /// Totals over all stored logs, computed in the database.
    func fetchLogSummary() async throws -> LogSummary
    /// The hosts with the most stored logs, most first.
    func fetchTopHosts(limit: Int) async throws -> [HostLogCount]
    func insert(_ log: LogEntry) async throws
    func deleteAllLogEntries() async throws
}

public extension LogEntryRepository {
    /// No method or status filter.
    func fetchLogs(limit: Int, offset: Int, searchText: String, host: String?, sort: LogSortOrder) async throws -> [LogEntry] {
        try await fetchLogs(limit: limit, offset: offset, searchText: searchText, host: host, filter: .none, sort: sort)
    }

    func fetchLogsCount(searchText: String, host: String?) async throws -> Int {
        try await fetchLogsCount(searchText: searchText, host: host, filter: .none)
    }

    /// Newest first, the order used before sorting was added.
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
    public var successCount: Int      // 2xx
    public var redirectCount: Int     // 3xx
    public var clientErrorCount: Int  // 4xx
    public var serverErrorCount: Int  // 5xx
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
