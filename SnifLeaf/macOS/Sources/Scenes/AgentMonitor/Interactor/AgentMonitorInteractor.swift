//
//  AgentMonitorInteractor.swift
//  SnifLeaf-macOS
//
//  Loads recent captured logs, manages AllowedHostsPolicy, and computes the
//  AI Agent Monitor report.
//

import Foundation
import Combine
import SnifLeafDomain
import SnifLeafApplication

@MainActor
public final class AgentMonitorInteractor: ObservableObject {
    @Published public private(set) var report: AgentMonitorReport = .empty
    @Published public private(set) var policy: AllowedHostsPolicy
    @Published public private(set) var isLoading = false
    @Published public var statusMessage: String?

    private let repository: LogEntryRepository
    private let policyFileURL: URL

    public init(
        repository: LogEntryRepository,
        policyFileURL: URL = AllowedHostsPolicy.defaultFileURL()
    ) {
        self.repository = repository
        self.policyFileURL = policyFileURL
        self.policy = AllowedHostsPolicy.load(from: policyFileURL)
    }

    public func refresh() {
        isLoading = true
        Task { @MainActor in
            defer { self.isLoading = false }
            do {
                let logs = try await repository.fetchLogs(
                    limit: 2000,
                    offset: 0,
                    searchText: "",
                    host: nil,
                    filter: .none,
                    sort: .newestFirst
                )
                self.report = AgentMonitorAnalyzer.analyze(logs: logs, policy: self.policy)
            } catch {
                self.statusMessage = "Could not load monitor data: \(error.localizedDescription)"
            }
        }
    }

    public func allowHost(_ host: String, for appName: String) {
        policy.allow(host: host, for: appName)
        savePolicy()
        refresh()
    }

    public func removeAllowedHost(_ host: String, for appName: String) {
        policy.remove(host: host, for: appName)
        savePolicy()
        refresh()
    }

    private func savePolicy() {
        do {
            try policy.save(to: policyFileURL)
            statusMessage = nil
        } catch {
            statusMessage = "Could not save allowed hosts: \(error.localizedDescription)"
        }
    }
}
