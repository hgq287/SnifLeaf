//
//  FetchPaginatedLogsUseCase.swift
//  SnifLeafDomain
//
//  Use case protocol: fetch paginated logs and total count.
//

import Foundation

public protocol FetchPaginatedLogsUseCase: AnyObject {
    /// `host`, when set, keeps only logs from exactly that host. It combines with `searchText`.
    /// `sort` sets the order of the rows across all pages.
    func loadPage(offset: Int, limit: Int, searchText: String, host: String?, sort: LogSortOrder) async throws -> (logs: [LogEntry], totalCount: Int)
}

public extension FetchPaginatedLogsUseCase {
    /// Newest first, the order used before sorting was added.
    func loadPage(offset: Int, limit: Int, searchText: String, host: String?) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: host, sort: .newestFirst)
    }

    func loadPage(offset: Int, limit: Int, searchText: String) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: nil, sort: .newestFirst)
    }
}
