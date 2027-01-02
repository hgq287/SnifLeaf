//
//  SecretsInteractor.swift
//  SnifLeaf-macOS
//
//  Loads secret findings across captured logs, filters them by rule, host, app,
//  and severity, provides a live before and after masking preview, and runs
//  undoable retroactive masking over earlier saved requests.
//

import Foundation
import Combine
import SnifLeafDomain
import SnifLeafApplication

public struct SecretFindingRow: Identifiable, Equatable {
    public let id: String
    public let logId: Int64
    public let timestamp: Date
    public let method: String
    public let host: String
    public let path: String
    public let processName: String
    public let finding: SecretFinding

    public init(
        logId: Int64,
        timestamp: Date,
        method: String,
        host: String,
        path: String,
        processName: String,
        finding: SecretFinding
    ) {
        self.id = "\(logId):\(finding.id)"
        self.logId = logId
        self.timestamp = timestamp
        self.method = method
        self.host = host
        self.path = path
        self.processName = processName
        self.finding = finding
    }
}

public struct RetroactiveMaskPreviewItem: Identifiable, Equatable {
    public let id: Int64
    public let method: String
    public let host: String
    public let path: String
    public let locations: [String]
    public let findingsCount: Int
}

public struct MaskingPreviewResult: Equatable {
    public let before: String
    public let after: String
    public let findings: [SecretFinding]
}

@MainActor
public final class SecretsInteractor: ObservableObject {
    @Published public private(set) var rows: [SecretFindingRow] = []
    @Published public private(set) var isLoading = false
    @Published public private(set) var errorMessage: String?

    @Published public var searchText = ""
    @Published public var selectedRuleId: String? = nil
    @Published public var selectedHost: String? = nil
    @Published public var selectedProcess: String? = nil
    @Published public var selectedSeverity: SecretSeverity? = nil

    // Retroactive masking state ("Mask Earlier Requests")
    @Published public private(set) var isScanningEarlier = false
    @Published public private(set) var isMaskingEarlier = false
    @Published public private(set) var maskingProgress: Double = 0
    @Published public private(set) var previewItems: [RetroactiveMaskPreviewItem] = []
    @Published public private(set) var statusBanner: String?
    @Published public private(set) var canUndoLastMasking = false

    private var pendingOriginalsToMask: [LogEntry] = []
    private var pendingMaskedEntries: [LogEntry] = []
    private var lastMaskedSnapshots: [LogEntry] = []

    public let rules: [SecretRule]
    private let repository: any LogEntryRepository
    private let scanner: SecretScanner
    private let redactionPolicy: SecretRedactionPolicy
    private var cancellables = Set<AnyCancellable>()

    public init(
        repository: any LogEntryRepository,
        scanner: SecretScanner,
        redactionPolicy: SecretRedactionPolicy,
        newLogPublisher: AnyPublisher<LogEntry, Never>? = nil
    ) {
        self.repository = repository
        self.scanner = scanner
        self.redactionPolicy = redactionPolicy
        self.rules = scanner.rules

        if let newLogPublisher {
            newLogPublisher
                .filter { $0.secretFindingsCount > 0 || !$0.secretFindings.isEmpty }
                .debounce(for: .milliseconds(350), scheduler: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.refresh()
                }
                .store(in: &cancellables)
        }
    }

    public var totalFindingsCount: Int {
        rows.count
    }

    public var availableRules: [(id: String, name: String)] {
        var seen = Set<String>()
        var result: [(id: String, name: String)] = []
        for row in rows where seen.insert(row.finding.ruleId).inserted {
            result.append((row.finding.ruleId, row.finding.ruleName))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var availableHosts: [String] {
        Array(Set(rows.map(\.host).filter { !$0.isEmpty }))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public var availableProcesses: [String] {
        Array(Set(rows.map(\.processName).filter { !$0.isEmpty }))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public var filteredRows: [SecretFindingRow] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return rows.filter { row in
            if let ruleId = selectedRuleId, row.finding.ruleId != ruleId { return false }
            if let host = selectedHost, row.host != host { return false }
            if let process = selectedProcess, row.processName != process { return false }
            if let severity = selectedSeverity, row.finding.severity != severity { return false }
            if !query.isEmpty {
                let hay = "\(row.finding.ruleName) \(row.host) \(row.path) \(row.processName) \(row.finding.maskedPreview) \(row.finding.location.title)".lowercased()
                if !hay.contains(query) { return false }
            }
            return true
        }
    }

    public func refresh() {
        isLoading = true
        errorMessage = nil
        Task {
            do {
                let filter = LogQueryFilter(hasSecrets: true)
                let logs = try await repository.fetchLogs(
                    limit: 500,
                    offset: 0,
                    searchText: "",
                    host: nil,
                    filter: filter,
                    sort: .newestFirst
                )
                var flattened: [SecretFindingRow] = []
                for log in logs {
                    guard let logId = log.id else { continue }
                    let host = log.host ?? ""
                    let path = log.path ?? ""
                    let app = log.processName ?? "Unknown"
                    for finding in log.secretFindings {
                        flattened.append(
                            SecretFindingRow(
                                logId: logId,
                                timestamp: log.timestamp,
                                method: log.method,
                                host: host,
                                path: path,
                                processName: app,
                                finding: finding
                            )
                        )
                    }
                }
                self.rows = flattened
                self.isLoading = false
            } catch {
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    /// Runs the active secret rules on sample text for a live before and after preview.
    public func previewMasking(sampleText: String, location: SecretLocation = .requestHeader) -> MaskingPreviewResult {
        let result = scanner.scan(text: sampleText, location: location)
        return MaskingPreviewResult(
            before: sampleText,
            after: result.redactedText,
            findings: result.findings
        )
    }

    /// Scans already saved requests to build a preview of what Mask Earlier Requests will change.
    public func prepareMaskEarlierRequests() async {
        isScanningEarlier = true
        errorMessage = nil
        previewItems = []
        pendingOriginalsToMask = []
        pendingMaskedEntries = []

        do {
            let summaries = try await repository.fetchLogs(
                limit: 5000,
                offset: 0,
                searchText: "",
                host: nil,
                filter: .none,
                sort: .newestFirst
            )
            let ids = summaries.compactMap(\.id)
            let fullLogs = try await repository.fetchLogs(ids: ids)

            let activePolicy = SecretRedactionPolicy(scanner: scanner, isEnabled: { true })
            var originals: [LogEntry] = []
            var maskedList: [LogEntry] = []
            var items: [RetroactiveMaskPreviewItem] = []

            for log in fullLogs {
                guard let id = log.id else { continue }
                let masked = activePolicy.apply(to: log)
                let changed =
                    masked.url != log.url
                    || masked.queryParams != log.queryParams
                    || masked.requestHeaders != log.requestHeaders
                    || masked.responseHeaders != log.responseHeaders
                    || masked.requestBodyContent != log.requestBodyContent
                    || masked.responseBodyContent != log.responseBodyContent
                    || masked.secretFindingsCount != log.secretFindingsCount
                if changed {
                    originals.append(log)
                    maskedList.append(masked)
                    let locs = Array(Set(masked.secretFindings.map { $0.location.title })).sorted()
                    items.append(
                        RetroactiveMaskPreviewItem(
                            id: id,
                            method: log.method,
                            host: log.host ?? "",
                            path: log.path ?? "",
                            locations: locs.isEmpty ? ["Secret"] : locs,
                            findingsCount: max(masked.secretFindingsCount, masked.secretFindings.count)
                        )
                    )
                }
            }

            self.pendingOriginalsToMask = originals
            self.pendingMaskedEntries = maskedList
            self.previewItems = items
            self.isScanningEarlier = false
        } catch {
            self.errorMessage = error.localizedDescription
            self.isScanningEarlier = false
        }
    }

    /// Applies retroactive masking over the previewed rows with progress and keeps an undo snapshot.
    public func applyMaskEarlierRequests() async {
        guard !pendingMaskedEntries.isEmpty else { return }
        isMaskingEarlier = true
        maskingProgress = 0
        errorMessage = nil

        let snapshots = pendingOriginalsToMask
        let toSave = pendingMaskedEntries
        let keepOriginals = SecretRedactionPolicy.keepOriginalsInDefaults()
        let batchSize = 50
        var processed = 0

        do {
            while processed < toSave.count {
                let end = min(processed + batchSize, toSave.count)
                let slice = Array(toSave[processed..<end])
                try await repository.restoreLogs(slice)

                if keepOriginals {
                    for idx in processed..<end {
                        let orig = snapshots[idx]
                        if let id = orig.id {
                            let savedOrig = LogEntryOriginal(
                                logEntryId: id,
                                url: orig.url,
                                requestHeaders: orig.requestHeaders,
                                responseHeaders: orig.responseHeaders,
                                requestBodyContent: orig.requestBodyContent,
                                responseBodyContent: orig.responseBodyContent,
                                savedAt: Date()
                            )
                            try await repository.saveOriginal(savedOrig)
                        }
                    }
                }

                processed = end
                maskingProgress = Double(processed) / Double(toSave.count)
            }

            lastMaskedSnapshots = snapshots
            canUndoLastMasking = true
            pendingOriginalsToMask = []
            pendingMaskedEntries = []
            previewItems = []
            statusBanner = "Masked \(toSave.count) earlier \(toSave.count == 1 ? "request" : "requests")."
            isMaskingEarlier = false
            refresh()
        } catch {
            errorMessage = error.localizedDescription
            isMaskingEarlier = false
        }
    }

    /// Restores the rows modified by the most recent Mask Earlier Requests run.
    public func undoLastMasking() async {
        guard !lastMaskedSnapshots.isEmpty else { return }
        let snapshots = lastMaskedSnapshots
        do {
            try await repository.restoreLogs(snapshots)
            lastMaskedSnapshots = []
            canUndoLastMasking = false
            statusBanner = "Restored \(snapshots.count) \(snapshots.count == 1 ? "request" : "requests") to previous values."
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Deletes all local-only saved originals while leaving masked requests untouched.
    public func clearSavedOriginals() async {
        do {
            let removed = try await repository.deleteAllOriginals()
            statusBanner = "Removed \(removed) local original \(removed == 1 ? "copy" : "copies")."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func fetchOriginal(for logId: Int64) async -> LogEntryOriginal? {
        try? await repository.fetchOriginal(for: logId)
    }
}
