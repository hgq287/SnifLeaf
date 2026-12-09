//
//  FetchPaginatedLogsUseCase.swift
//  SnifLeafDomain
//
//  Use case protocol: fetch paginated logs and total count.
//

import Foundation

public protocol FetchPaginatedLogsUseCase: AnyObject {
    /// `host`, when set, keeps only logs from exactly that host. It combines with `searchText`.
    func loadPage(offset: Int, limit: Int, searchText: String, host: String?) async throws -> (logs: [LogEntry], totalCount: Int)
}

public extension FetchPaginatedLogsUseCase {
    func loadPage(offset: Int, limit: Int, searchText: String) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(offset: offset, limit: limit, searchText: searchText, host: nil)
    }
}
