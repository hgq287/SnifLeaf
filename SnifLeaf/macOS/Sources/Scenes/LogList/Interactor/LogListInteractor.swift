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
    /// When set, the list shows only logs whose host is exactly this value.
    /// It is applied in the database, together with the search text.
    @Published public var hostFilter: String?
    /// The order of the list. It is applied in the database, so every page follows it.
    @Published public private(set) var sortOrder: LogSortOrder = .newestFirst
    /// The method and status chips that are on. Applied in the database, like the host filter.
    @Published public var chipFilter: LogQueryFilter = .none
    /// New logs the user has not seen yet, shown as the "N new requests" banner.
    @Published private(set) var newRequests = NewRequestsBanner()
    /// Whether the Clear All Logs confirmation is open. Set by requestClearAll().
    @Published public var isClearConfirmationShown = false
    /// How many logs the confirmation says will be removed: all stored logs, not only the filtered ones.
    @Published public private(set) var clearConfirmationCount = 0
    /// Goes up each time the first page of a fresh load has arrived, so views can check
    /// that their selection still belongs to the list.
    @Published public private(set) var completedReloads = 0

    /// Set by the list while it scrolls. Not published, because it changes on every scroll step.
    var isListAtTop = true {
        didSet {
            guard isListAtTop, !oldValue else { return }
            newRequests.reachedTop(isDefaultSort: sortOrder == .newestFirst)
        }
    }
    /// The search text of the rows on screen. The typed text waits for a short pause and
    /// needs two letters, so live logs are matched against what was really searched.
    private var appliedSearchText = ""

    private var itemsPerPage: Int = 50
    private var loadedOffset: Int = 0
    /// Goes up on every reset, so results from an older filter are ignored.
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
                // A new log that the search or a filter would hide does not belong in the list.
                guard self.belongsInList(newLog) else { return }
                guard !self.logs.contains(where: { $0.id == newLog.id }) else { return }
                self.totalLogsCount += 1
                // Counted before the insert, while the list still knows if the user is at the top.
                self.newRequests.logArrived(
                    isAtTop: self.isListAtTop,
                    isDefaultSort: self.sortOrder == .newestFirst
                )
                // Only the newest first order has a fixed place for a new log: the top.
                // With any other order the log is not added to the list, so nothing moves.
                // It shows up after the next reload, and the count still goes up.
                if self.sortOrder == .newestFirst {
                    self.logs.insert(newLog, at: 0)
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

    /// Shows logs from one host only, or from all hosts when `host` is nil.
    public func setHostFilter(_ host: String?) {
        hostFilter = host
    }

    /// Sorts by `key`. Choosing the column that is already sorted flips the direction.
    /// A new column starts in the direction given by `ascendingFirst`.
    public func sort(by key: LogSortKey, ascendingFirst: Bool) {
        if sortOrder.key == key {
            sortOrder.ascending.toggle()
        } else {
            sortOrder = LogSortOrder(key: key, ascending: ascendingFirst)
        }
    }

    /// Goes back to the default order, newest first.
    public func resetSort() {
        sortOrder = .newestFirst
    }

    /// Removes the search text, the host filter and the method and status chips, so all logs show again.
    public func clearFilters() {
        searchText = ""
        hostFilter = nil
        chipFilter = .none
    }

    /// Whether a host, method or status filter is on. The search text is not counted.
    public var hasActiveFilters: Bool {
        hostFilter != nil || !chipFilter.isEmpty
    }

    /// Escape in the log list: clears the search first, then the filters.
    /// Returns false when there was nothing to clear.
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

    /// The user clicked the new requests banner. Clears the count, goes back to newest
    /// first when needed, and tells the list whether it must scroll to the top.
    func showNewRequests() -> NewRequestsBanner.ShowAction {
        let action = newRequests.show(isDefaultSort: sortOrder == .newestFirst)
        if action == .resetSortAndScrollToTop {
            resetSort()
        }
        return action
    }

    /// Asks before clearing: reads how many logs are stored, then opens the confirmation.
    /// Nothing happens when there are no logs. The real clear only runs from confirmClearAll().
    public func requestClearAll() {
        Task { @MainActor in
            let count = (try? await logRepository.fetchLogsCount(searchText: "", host: nil, filter: .none)) ?? logs.count
            guard count > 0 else { return }
            clearConfirmationCount = count
            isClearConfirmationShown = true
        }
    }

    /// Runs after the user confirmed in the dialog.
    public func confirmClearAll() {
        isClearConfirmationShown = false
        deleteAllLogs()
    }

    // The same rules as the database query, for a log that arrives live.
    /// Whether the inspector should keep showing this log after a reload.
    /// See InspectorSelectionPolicy for the rules.
    func keepsSelection(_ log: SnifLeafDomain.LogEntry) -> Bool {
        InspectorSelectionPolicy.keepsSelection(
            isInList: logs.contains { $0.id == log.id },
            matchesFilters: belongsInList(log),
            totalCount: totalLogsCount
        )
    }

    private func belongsInList(_ log: SnifLeafDomain.LogEntry) -> Bool {
        if let host = hostFilter, log.host != host { return false }
        guard chipFilter.matches(method: log.method, statusCode: log.statusCode) else { return false }
        return Self.matchesSearch(log, text: appliedSearchText)
    }

    // Like the SQL LIKE in the repository: a substring match without case on url, host,
    // method and status code.
    private static func matchesSearch(_ log: SnifLeafDomain.LogEntry, text: String) -> Bool {
        guard !text.isEmpty else { return true }
        let needle = text.lowercased()
        let fields = [log.url, log.host ?? "", log.method, String(log.statusCode)]
        return fields.contains { $0.lowercased().contains(needle) }
    }

    private func resetAndLoadLogs() {
        // A reset always runs, even while a page is loading, so a new filter is never dropped.
        // The generation check below throws away results from the older request.
        loadGeneration += 1
        isLoading = false
        appliedSearchText = searchText
        newRequests.listReloaded()
        loadedOffset = 0
        logs = []
        hasMoreLogs = true
        loadPage(offset: 0, clearExisting: true)
        fetchTotalLogsCount()
    }

    private func loadPage(offset: Int, clearExisting: Bool) {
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
                    self.totalLogsCount = totalCount
                    self.updateHasMoreLogsState()
                    // A short page means the database has no more rows, whatever the count says.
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
        loadPage(offset: loadedOffset, clearExisting: false)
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

    // Compares rows read from the database with the total, not rows in the list.
    // With a sort other than newest first, a new log raises the total but is not added,
    // so the next page read picks up the one extra row and the list can still end.
    private func updateHasMoreLogsState() {
        hasMoreLogs = loadedOffset < totalLogsCount
    }

    public func deleteAllLogs() {
        Task { @MainActor in
            isLoading = true
            do {
                try await logRepository.deleteAllLogEntries()
                print("LogListInteractor: All log entries deleted successfully.")
            } catch {
                print("LogListInteractor: Failed to delete all log entries: \(error.localizedDescription)")
            }
            isLoading = false
        }
    }
}
