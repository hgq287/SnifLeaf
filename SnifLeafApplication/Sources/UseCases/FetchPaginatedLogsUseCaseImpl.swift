//
//  FetchPaginatedLogsUseCaseImpl.swift
//  SnifLeafApplication
//

import Foundation
import SnifLeafDomain

public final class FetchPaginatedLogsUseCaseImpl: FetchPaginatedLogsUseCase {
    private let repository: LogEntryRepository

    public init(repository: LogEntryRepository) {
        self.repository = repository
    }

    public func loadPage(
        offset: Int,
        limit: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> (logs: [LogEntry], totalCount: Int) {
        try await loadPage(cursor: nil, offset: offset, limit: limit, searchText: searchText, host: host, filter: filter, sort: sort)
    }

    public func loadPage(
        cursor: LogPageCursor?,
        offset: Int,
        limit: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> (logs: [LogEntry], totalCount: Int) {
        async let logsTask = repository.fetchLogs(
            limit: limit,
            cursor: cursor,
            offset: offset,
            searchText: searchText,
            host: host,
            filter: filter,
            sort: sort
        )
        async let countTask = repository.fetchLogsCount(searchText: searchText, host: host, filter: filter)
        let (logs, totalCount) = try await (logsTask, countTask)
        return (logs, totalCount)
    }
}
