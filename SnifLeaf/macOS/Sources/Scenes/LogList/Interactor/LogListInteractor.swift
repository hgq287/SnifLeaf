//
//  LogListInteractor.swift
//  SnifLeaf-macOS
//

import Foundation
import SwiftUI
import Combine
import SnifLeafDomain
import SnifLeafApplication
import SnifLeafCore

public final class LogListInteractor: ObservableObject {

    private let fetchPaginatedLogs: FetchPaginatedLogsUseCase
    private let logRepository: LogEntryRepository
    private let newLogPublisher: AnyPublisher<SnifLeafDomain.LogEntry, Never>
    private var cancellables = Set<AnyCancellable>()

    @Published public var logs: [SnifLeafDomain.LogEntry] = []
    @Published public var searchText: String = ""
    @Published public var isLoading: Bool = false
    @Published public var hasMoreLogs: Bool = true
    @Published public var totalLogsCount: Int = 0
    @Published public var hostFilter: String?
    @Published public private(set) var sortOrder: LogSortOrder = .newestFirst
    @Published public var chipFilter: LogQueryFilter = .none
    @Published private(set) var newRequests = NewRequestsBanner()
    @Published public var isClearConfirmationShown = false
    @Published public private(set) var clearConfirmationCount = 0
    @Published public private(set) var completedReloads = 0
    @Published public private(set) var undoBannerMessage: String?
    @Published public var focusedLogID: Int64?

    private var pendingUndoLogs: [SnifLeafDomain.LogEntry] = []
    private var undoDismissTask: Task<Void, Never>?

    var isListAtTop = true {
        didSet {
            guard isListAtTop, !oldValue else { return }
            newRequests.reachedTop(isDefaultSort: sortOrder == .newestFirst)
        }
    }
    private var appliedSearchText = ""

    private var itemsPerPage: Int = 50
    private var loadedOffset: Int = 0
    private var lastCursor: LogPageCursor?
    private var loadGeneration: Int = 0

    public init(
        fetchPaginatedLogs: FetchPaginatedLogsUseCase,
        logRepository: LogEntryRepository,
        newLogPublisher: AnyPublisher<SnifLeafDomain.LogEntry, Never>
    ) {
        self.fetchPaginatedLogs = fetchPaginatedLogs
        self.logRepository = logRepository
        self.newLogPublisher = newLogPublisher

        $searchText
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
            .removeDuplicates()
            .filter { $0.isEmpty || $0.count > 1 }
            .sink { [weak self] _ in self?.resetAndLoadLogs() }
            .store(in: &cancellables)

        $hostFilter
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resetAndLoadLogs() }
            .store(in: &cancellables)

        $chipFilter
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resetAndLoadLogs() }
            .store(in: &cancellables)

        $sortOrder
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resetAndLoadLogs() }
            .store(in: &cancellables)

        newLogPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newLog in
                guard let self = self else { return }
                guard self.belongsInList(newLog) else { return }
                guard !self.logs.contains(where: { $0.id == newLog.id }) else { return }
                self.totalLogsCount += 1
                self.newRequests.logArrived(
                    isAtTop: self.isListAtTop,
                    isDefaultSort: self.sortOrder == .newestFirst
                )
                if self.sortOrder == .newestFirst {
                    // Store summary fields in the list; bodies load lazily when selected.
                    let summary = Self.stripBodies(newLog)
                    self.logs.insert(summary, at: 0)
                    self.loadedOffset += 1
                }
                self.updateHasMoreLogsState()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .GRDBDidUpdate)
            .sink { [weak self] _ in self?.resetAndLoadLogs() }
            .store(in: &cancellables)

        resetAndLoadLogs()
    }

    private static func stripBodies(_ log: SnifLeafDomain.LogEntry) -> SnifLeafDomain.LogEntry {
        SnifLeafDomain.LogEntry(
            id: log.id,
            timestamp: log.timestamp,
            method: log.method,
            url: log.url,
            host: log.host,
            path: log.path,
            queryParams: log.queryParams,
            requestSize: log.requestSize,
            responseSize: log.responseSize,
            statusCode: log.statusCode,
            latency: log.latency,
            requestHeaders: log.requestHeaders,
            responseHeaders: log.responseHeaders,
            requestBodyContent: nil,
            responseBodyContent: nil,
            trafficCategory: log.trafficCategory,
            processName: log.processName,
            processId: log.processId,
            secretFindingsCount: log.secretFindingsCount,
            secretFindings: log.secretFindings
        )
    }

    /// Loads the full log entry (including request and response bodies) for the inspector or export.
    public func loadFullEntry(id: Int64) async -> SnifLeafDomain.LogEntry? {
        try? await logRepository.fetchLog(by: id)
    }

    /// Loads full entries (including bodies) for export.
    public func loadFullEntries(ids: [Int64]) async -> [SnifLeafDomain.LogEntry] {
        (try? await logRepository.fetchLogs(ids: ids)) ?? []
    }

    public func setProcessFilter(_ processName: String?) {
        let trimmed = processName?.trimmingCharacters(in: .whitespacesAndNewlines)
        chipFilter.processName = (trimmed?.isEmpty == false) ? trimmed : nil
    }

    public func setHostFilter(_ host: String?) {
        hostFilter = host
    }

    public func sort(by key: LogSortKey, ascendingFirst: Bool) {
        if sortOrder.key == key {
            sortOrder.ascending.toggle()
        } else {
            sortOrder = LogSortOrder(key: key, ascending: ascendingFirst)
        }
    }

    public func resetSort() {
        sortOrder = .newestFirst
    }

    public func clearFilters() {
        searchText = ""
        hostFilter = nil
        chipFilter = .none
    }

    public var hasActiveFilters: Bool {
        hostFilter != nil || !chipFilter.isEmpty
    }

    @discardableResult
    public func handleEscape() -> Bool {
        switch LogListKeyboard.escapeAction(searchText: searchText, hasFilters: hasActiveFilters) {
        case .clearSearch:
            searchText = ""
            return true
        case .clearFilters:
            hostFilter = nil
            chipFilter = .none
            return true
        case .nothing:
            return false
        }
    }

    func showNewRequests() -> NewRequestsBanner.ShowAction {
        let action = newRequests.show(isDefaultSort: sortOrder == .newestFirst)
        if action == .resetSortAndScrollToTop {
            resetSort()
        }
        return action
    }

    public func requestClearAll() {
        Task { @MainActor in
            let count = (try? await logRepository.fetchLogsCount(searchText: "", host: nil, filter: .none)) ?? logs.count
            guard count > 0 else { return }
            clearConfirmationCount = count
            isClearConfirmationShown = true
        }
    }

    public func confirmClearAll() {
        isClearConfirmationShown = false
        deleteAllLogs()
    }

    /// Deletes the given log IDs and keeps a temporary copy so the user can undo.
    public func deleteLogs(ids: [Int64]) {
        guard !ids.isEmpty else { return }
        Task { @MainActor in
            do {
                let removed = try await logRepository.deleteLogs(ids: ids)
                guard !removed.isEmpty else { return }
                pendingUndoLogs = removed
                let count = removed.count
                undoBannerMessage = count == 1 ? "Deleted 1 request." : "Deleted \(count) requests."
                scheduleUndoAutoDismiss()
            } catch {
                print("LogListInteractor: Failed to delete logs: \(error.localizedDescription)")
            }
        }
    }

    public func undoLastDelete() {
        let toRestore = pendingUndoLogs
        guard !toRestore.isEmpty else { return }
        pendingUndoLogs = []
        undoBannerMessage = nil
        undoDismissTask?.cancel()
        undoDismissTask = nil

        Task { @MainActor in
            do {
                try await logRepository.restoreLogs(toRestore)
            } catch {
                print("LogListInteractor: Failed to restore deleted logs: \(error.localizedDescription)")
            }
        }
    }

    public func dismissUndoBanner() {
        pendingUndoLogs = []
        undoBannerMessage = nil
        undoDismissTask?.cancel()
        undoDismissTask = nil
    }

    private func scheduleUndoAutoDismiss() {
        undoDismissTask?.cancel()
        undoDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled else { return }
            self?.dismissUndoBanner()
        }
    }

    func keepsSelection(_ log: SnifLeafDomain.LogEntry) -> Bool {
        InspectorSelectionPolicy.keepsSelection(
            isInList: logs.contains { $0.id == log.id },
            matchesFilters: belongsInList(log),
            totalCount: totalLogsCount
        )
    }

    private func belongsInList(_ log: SnifLeafDomain.LogEntry) -> Bool {
        if let host = hostFilter, log.host != host { return false }
        guard chipFilter.matches(method: log.method, statusCode: log.statusCode, processName: log.processName, secretFindingsCount: log.secretFindingsCount) else { return false }
        return Self.matchesSearch(log, text: appliedSearchText, includeBodies: chipFilter.searchBodies)
    }

    private static func matchesSearch(_ log: SnifLeafDomain.LogEntry, text: String, includeBodies: Bool = false) -> Bool {
        guard !text.isEmpty else { return true }
        let needle = text.lowercased()
        let fields = [log.url, log.host ?? "", log.method, String(log.statusCode), log.processName ?? ""]
        if fields.contains(where: { $0.lowercased().contains(needle) }) {
            return true
        }
        guard includeBodies else { return false }
        if let req = log.requestBodyContent, let s = String(data: req, encoding: .utf8), s.lowercased().contains(needle) {
            return true
        }
        if let res = log.responseBodyContent, let s = String(data: res, encoding: .utf8), s.lowercased().contains(needle) {
            return true
        }
        return false
    }

    public func saveReplayedLog(_ entry: SnifLeafDomain.LogEntry) async {
        do {
            try await logRepository.insert(entry)
        } catch {
            print("LogListInteractor: Failed to save replayed request: \(error.localizedDescription)")
        }
    }

    public func importSessionEntries(_ entries: [SnifLeafDomain.LogEntry]) async throws -> Int {
        guard !entries.isEmpty else { return 0 }
        let prepared = SessionArchiveService.preparedForImport(entries)
        try await logRepository.insertBatch(prepared)
        await MainActor.run {
            self.resetAndLoadLogs()
        }
        return prepared.count
    }

    private func resetAndLoadLogs() {
        loadGeneration += 1
        isLoading = false
        appliedSearchText = searchText
        newRequests.listReloaded()
        loadedOffset = 0
        lastCursor = nil
        logs = []
        hasMoreLogs = true
        loadPage(cursor: nil, offset: 0, clearExisting: true)
        fetchTotalLogsCount()
    }

    private func loadPage(cursor: LogPageCursor?, offset: Int, clearExisting: Bool) {
        guard !isLoading else { return }
        isLoading = true

        let generation = loadGeneration
        let searchText = self.searchText
        let host = self.hostFilter
        let filter = self.chipFilter
        let sort = self.sortOrder
        let limit = itemsPerPage

        Task {
            do {
                let (fetchedLogs, totalCount) = try await fetchPaginatedLogs.loadPage(
                    cursor: cursor,
                    offset: offset,
                    limit: limit,
                    searchText: searchText,
                    host: host,
                    filter: filter,
                    sort: sort
                )
                await MainActor.run {
                    guard generation == self.loadGeneration else { return }
                    if clearExisting {
                        self.logs = fetchedLogs
                        self.completedReloads += 1
                    } else {
                        let existingIds = Set(self.logs.compactMap { $0.id })
                        let unique = fetchedLogs.filter { log in
                            guard let id = log.id else { return false }
                            return !existingIds.contains(id)
                        }
                        self.logs.append(contentsOf: unique)
                    }
                    self.loadedOffset = offset + fetchedLogs.count
                    if let last = fetchedLogs.last, let lastId = last.id {
                        self.lastCursor = LogPageCursor(timestamp: last.timestamp, id: lastId)
                    }
                    self.totalLogsCount = totalCount
                    self.updateHasMoreLogsState()
                    if fetchedLogs.count < limit {
                        self.hasMoreLogs = false
                    }
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    guard generation == self.loadGeneration else { return }
                    print("LogListInteractor: Failed to load logs: \(error.localizedDescription)")
                    self.hasMoreLogs = false
                    self.isLoading = false
                }
            }
        }
    }

    public func loadNextPage() {
        guard !isLoading && hasMoreLogs else { return }
        let cursor = sortOrder.key == .time ? lastCursor : nil
        loadPage(cursor: cursor, offset: loadedOffset, clearExisting: false)
    }

    private func fetchTotalLogsCount() {
        let generation = loadGeneration
        let searchText = self.searchText
        let host = self.hostFilter
        let filter = self.chipFilter
        Task { @MainActor in
            do {
                let count = try await logRepository.fetchLogsCount(searchText: searchText, host: host, filter: filter)
                guard generation == self.loadGeneration else { return }
                self.totalLogsCount = count
                self.updateHasMoreLogsState()
            } catch {
                guard generation == self.loadGeneration else { return }
                self.totalLogsCount = self.logs.count
            }
        }
    }

    private func updateHasMoreLogsState() {
        hasMoreLogs = loadedOffset < totalLogsCount
    }

    public func deleteAllLogs() {
        Task { @MainActor in
            isLoading = true
            do {
                try await logRepository.deleteAllLogEntries()
            } catch {
                print("LogListInteractor: Failed to delete all log entries: \(error.localizedDescription)")
            }
            isLoading = false
        }
    }
}
