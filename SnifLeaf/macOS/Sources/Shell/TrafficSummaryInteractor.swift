//
//  TrafficSummaryInteractor.swift
//  SnifLeaf-macOS
//
//  Totals for the status bar and the Hosts list in the sidebar.
//  Both come from database aggregates over all stored logs, so the
//  list filters do not change them and no log bodies are loaded.
//

import Foundation
import Combine
import SnifLeafDomain
import SnifLeafCore

@MainActor
public final class TrafficSummaryInteractor: ObservableObject {
    /// How many hosts the sidebar shows.
    public static let hostLimit = 8

    @Published public private(set) var summary: LogSummary = .empty
    @Published public private(set) var topHosts: [HostLogCount] = []
    @Published public private(set) var topProcesses: [ProcessLogCount] = []

    private let repository: LogEntryRepository
    private var cancellables = Set<AnyCancellable>()
    private var refreshTask: Task<Void, Never>?

    public init(
        repository: LogEntryRepository,
        newLogPublisher: AnyPublisher<SnifLeafDomain.LogEntry, Never>
    ) {
        self.repository = repository

        // New logs can arrive many times a second, so refresh at most twice a second.
        newLogPublisher
            .map { _ in () }
            .merge(with: NotificationCenter.default.publisher(for: .GRDBDidUpdate).map { _ in () })
            .throttle(for: .milliseconds(500), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] in self?.refresh() }
            .store(in: &cancellables)

        refresh()
    }

    public func refresh() {
        refreshTask?.cancel()
        let repository = self.repository
        refreshTask = Task { [weak self] in
            do {
                async let summary = repository.fetchLogSummary()
                async let hosts = repository.fetchTopHosts(limit: Self.hostLimit)
                async let processes = repository.fetchTopProcesses(limit: Self.hostLimit)
                let (newSummary, newHosts, newProcesses) = try await (summary, hosts, processes)
                guard !Task.isCancelled, let self else { return }
                self.summary = newSummary
                self.topHosts = newHosts
                self.topProcesses = newProcesses
            } catch {
                print("TrafficSummaryInteractor: Failed to load totals: \(error.localizedDescription)")
            }
        }
    }
}
