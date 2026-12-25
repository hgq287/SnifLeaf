//
//  FetchPaginatedLogsUseCase.swift
//  SnifLeafDomain
//
//  Use case protocol: fetch paginated logs and total count.
//

import Foundation

public protocol FetchPaginatedLogsUseCase: AnyObject {
    func loadPage(
        offset: Int,
        limit: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> (logs: [LogEntry], totalCount: Int)

    func loadPage(
        cursor: LogPageCursor?,
        offset: Int,
        limit: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> (logs: [LogEntry], totalCount: Int)
}

public extension FetchPaginatedLogsUseCase {
    func loadPage(
        cursor: LogPageCursor?,
        offset: Int,
        limit: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: host, filter: filter, sort: sort)
    }

    func loadPage(offset: Int, limit: Int, searchText: String, host: String?, sort: LogSortOrder) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: host, filter: .none, sort: sort)
    }

    func loadPage(offset: Int, limit: Int, searchText: String, host: String?) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: host, sort: .newestFirst)
    }

    func loadPage(offset: Int, limit: Int, searchText: String) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: nil, sort: .newestFirst)
    }
}
