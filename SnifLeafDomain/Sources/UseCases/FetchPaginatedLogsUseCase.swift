//
//  FetchPaginatedLogsUseCase.swift
//  SnifLeafDomain
//
//  Use case protocol: fetch paginated logs and total count.
//

import Foundation

public protocol FetchPaginatedLogsUseCase: AnyObject {
    /// `host`, when set, keeps only logs from exactly that host. `filter` holds the method and
    /// status chips. All of them combine with `searchText`, and the count uses the same filters.
    /// `sort` sets the order of the rows across all pages.
    func loadPage(offset: Int, limit: Int, searchText: String, host: String?, filter: LogQueryFilter, sort: LogSortOrder) async throws -> (logs: [LogEntry], totalCount: Int)
}

public extension FetchPaginatedLogsUseCase {
    /// No method or status filter.
    func loadPage(offset: Int, limit: Int, searchText: String, host: String?, sort: LogSortOrder) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: host, filter: .none, sort: sort)
    }

    /// Newest first, the order used before sorting was added.
    func loadPage(offset: Int, limit: Int, searchText: String, host: String?) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: host, sort: .newestFirst)
    }

    func loadPage(offset: Int, limit: Int, searchText: String) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: nil, sort: .newestFirst)
    }
}
