//
//  LogEntryRepository.swift
//  SnifLeafDomain
//
//  Port: repository protocol for log entry persistence.
//

import Foundation

public protocol LogEntryRepository: AnyObject {
    /// Loads one page of logs, newest first.
    /// `searchText` is a substring match. `host`, when set, keeps only logs whose host is exactly that value.
    /// Both filters apply together.
    func fetchLogs(limit: Int, offset: Int, searchText: String, host: String?) async throws -> [LogEntry]
    /// Counts logs with the same filters as `fetchLogs`.
    func fetchLogsCount(searchText: String, host: String?) async throws -> Int
    /// Totals over all stored logs, computed in the database.
    func fetchLogSummary() async throws -> LogSummary
    /// The hosts with the most stored logs, most first.
    func fetchTopHosts(limit: Int) async throws -> [HostLogCount]
    func insert(_ log: LogEntry) async throws
    func deleteAllLogEntries() async throws
}

public extension LogEntryRepository {
    func fetchLogs(limit: Int, offset: Int, searchText: String) async throws -> [LogEntry] {
        try await fetchLogs(limit: limit, offset: offset, searchText: searchText, host: nil)
    }

    func fetchLogsCount(searchText: String) async throws -> Int {
        try await fetchLogsCount(searchText: searchText, host: nil)
    }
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
