//
//  BenchmarkInteractor.swift
//  SnifLeaf-macOS
//
//  Loads the Benchmarks data for the chosen dimension and time range into AppState.
//

import Foundation
import Combine
import SnifLeafDomain
import SnifLeafApplication

@MainActor
final class BenchmarkInteractor {
    private unowned let appState: AppState
    private let fetchBenchmarksUseCase: FetchBenchmarksUseCase

    // Each load gets a number. A slow load that finishes after a newer one has started
    // is dropped, so quick changes of the controls never show old numbers.
    private var loadNumber = 0

    init(appState: AppState, fetchBenchmarksUseCase: FetchBenchmarksUseCase) {
        self.appState = appState
        self.fetchBenchmarksUseCase = fetchBenchmarksUseCase
    }

    func fetchBenchmarks() {
        loadNumber += 1
        let number = loadNumber
        let dimension = appState.selectedDimension
        let startDate = appState.selectedTimeRange.startDate()
        let useCase = fetchBenchmarksUseCase

        appState.isLoadingBenchmarks = true
        appState.benchmarkErrorMessage = nil
        appState.benchmarkErrorDetail = nil

        Task {
            do {
                // The summary cards and the distribution need every request in the range,
                // so the samples are loaded next to the grouped metrics.
                async let samples = useCase.fetchLatencySamples(since: startDate)
                let metrics: [BenchmarkMetrics]
                switch dimension {
                case .category:
                    metrics = try await useCase.fetchCategoryBenchmarks(since: startDate)
                case .endpoint:
                    // All endpoints. An earlier version only showed URLs containing "google".
                    metrics = try await useCase.fetchEndpointBenchmarks(since: startDate, filterByUrlContains: nil)
                }
                let loadedSamples = try await samples
                guard number == loadNumber else { return }

                // The other dimension's rows may be from another time range now, so they are
                // dropped and loaded again when that dimension is chosen.
                switch dimension {
                case .category:
                    appState.categoryBenchmarks = metrics
                    appState.endpointBenchmarks = []
                case .endpoint:
                    appState.endpointBenchmarks = metrics
                    appState.categoryBenchmarks = []
                }
                appState.latencySamples = loadedSamples
                appState.isLoadingBenchmarks = false
            } catch {
                guard number == loadNumber else { return }
                appState.benchmarkErrorMessage = "Benchmarks could not be loaded from the local database right now. Try refreshing or check Capture Status."
                appState.benchmarkErrorDetail = error.localizedDescription
                appState.isLoadingBenchmarks = false
            }
        }
    }
}
