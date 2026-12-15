//
//  AnomaliesInteractor.swift
//  SnifLeaf-macOS
//
//  Runs the on-device anomaly model over recent requests and publishes the ones it flags.
//

import Foundation
import CoreML
import Combine
import SnifLeafDomain
import SnifLeafApplication

public final class AnomaliesInteractor: ObservableObject {
    private let fetchPaginatedLogs: FetchPaginatedLogsUseCase

    /// How many of the newest requests are checked each time.
    static let analysisLimit = 500

    @Published public var anomalies: [SnifLeafDomain.LogEntry] = []
    @Published public var isSystemHealthy: Bool = true
    /// How many requests the last check looked at.
    @Published public private(set) var analyzedCount = 0
    /// The usual (median) latency in seconds for each host, from the last check.
    @Published public private(set) var usualLatencyByHost: [String: Double] = [:]
    /// True when the model could not be loaded, so nothing was checked.
    @Published public private(set) var isModelUnavailable = false
    @Published public private(set) var isAnalyzing = false

    private var aiModel: EndpointAnomalyDetector?

    public init(fetchPaginatedLogs: FetchPaginatedLogsUseCase) {
        self.fetchPaginatedLogs = fetchPaginatedLogs
        setupModel()
        refresh()
    }

    /// Checks the newest requests again. Called when the screen opens, so it shows
    /// traffic captured since the app started.
    public func refresh() {
        Task { @MainActor in
            guard !isAnalyzing else { return }
            isAnalyzing = true
            defer { isAnalyzing = false }
            #if DEBUG
            if let sample = DebugAnomalySamples.makeIfRequested() {
                apply(sample.flagged, analyzed: sample.analyzed)
                return
            }
            #endif
            do {
                let (entries, _) = try await fetchPaginatedLogs.loadPage(offset: 0, limit: Self.analysisLimit, searchText: "")
                let result = await Task.detached(priority: .utility) { [aiModel] in
                    Self.analyze(entries, model: aiModel)
                }.value
                apply(result, analyzed: entries)
            } catch {
                print("AnomaliesInteractor: could not load logs: \(error)")
            }
        }
    }

    private func setupModel() {
        do {
            let config = MLModelConfiguration()
            aiModel = try EndpointAnomalyDetector(configuration: config)
        } catch {
            isModelUnavailable = true
            print("AI Model failed to load: \(error)")
        }
    }

    /// Kept for callers that already have entries, for example tests or previews.
    func analyzeEntries(_ entries: [SnifLeafDomain.LogEntry]) {
        let result = Self.analyze(entries, model: aiModel)
        DispatchQueue.main.async {
            self.apply(result, analyzed: entries)
        }
    }

    @MainActor
    private func apply(_ flagged: [SnifLeafDomain.LogEntry], analyzed: [SnifLeafDomain.LogEntry]) {
        anomalies = flagged
        isSystemHealthy = flagged.isEmpty
        analyzedCount = analyzed.count
        usualLatencyByHost = AnomalyBaseline.medians(analyzed.map { ($0.host ?? "", $0.latency) })
    }

    private static func analyze(_ entries: [SnifLeafDomain.LogEntry], model: EndpointAnomalyDetector?) -> [SnifLeafDomain.LogEntry] {
        guard let model else { return [] }
        return entries.filter { entry in
            let input = EndpointAnomalyDetectorInput(
                latency: entry.latency,
                requestSize: Double(entry.requestSize),
                responseSize: Double(entry.responseSize)
            )
            return (try? model.prediction(input: input))?.is_anomaly == 1
        }
    }
}
