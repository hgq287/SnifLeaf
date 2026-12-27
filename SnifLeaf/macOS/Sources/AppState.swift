//
//  AppState.swift
//  SnifLeaf-macOS
//
//  Composition root: builds repositories, use cases, and interactors.
//

import Foundation
import SwiftUI
import AppKit
import Shared
import SnifLeafCore
import SnifLeafApplication
import SnifLeafDomain
import Combine

@MainActor
public final class AppState: ObservableObject {

    // MARK: - Injected to views
    @Published public var logProcessor: LogProcessor
    @Published public var proxyManager: MitmProcessManager
    @Published public var logListInteractor: LogListInteractor
    @Published public var amomaliesInteractor: AnomaliesInteractor
    @Published public var trafficSummaryInteractor: TrafficSummaryInteractor
    @Published public var agentMonitorInteractor: AgentMonitorInteractor
    @Published public private(set) var databaseError: String?

    // MARK: - Benchmark state
    @Published public var categoryBenchmarks: [SnifLeafDomain.BenchmarkMetrics] = []
    @Published public var endpointBenchmarks: [SnifLeafDomain.BenchmarkMetrics] = []
    /// Every request in the selected time range, for the summary cards and the latency distribution.
    @Published public var latencySamples: [SnifLeafDomain.LatencySample] = []
    @Published public var selectedDimension: BenchmarkDimension = .category
    @Published public var selectedTimeRange: TimeRange = .last7Days
    @Published public var categoryMetrics: [SnifLeafDomain.TrafficCategory: SnifLeafDomain.BenchmarkMetrics] = [:]
    @Published public var endpointMetrics: [String: SnifLeafDomain.BenchmarkMetrics] = [:]
    @Published public var isLoadingBenchmarks: Bool = false
    @Published public var benchmarkErrorMessage: String?

    private let logRepository: GRDBLogEntryRepository
    private var benchmarkInteractor: BenchmarkInteractor!
    private var cancellables = Set<AnyCancellable>()
    #if DEBUG
    private var debugLiveLogFeed: AnyCancellable?
    #endif

    public init() {
        let dbManager = GRDBManager.shared
        let dbURL = AppConfig.databaseURL
        dbManager.openDatabase(databaseURL: dbURL)
        dbManager.migrateDatabase()
        self.databaseError = dbManager.startupError

        let repo = GRDBLogEntryRepository(manager: dbManager)
        self.logRepository = repo
        let newLogSubject = PassthroughSubject<SnifLeafDomain.LogEntry, Never>()
        repo.onLogInserted = { newLogSubject.send($0) }

        let benchmarkService = SnifLeafCore.BenchmarkService(dbPool: dbManager.dbPool)
        let benchmarkRepository = GRDBBenchmarkRepository(benchmarkService: benchmarkService)

        let fetchPaginatedLogsUseCase = FetchPaginatedLogsUseCaseImpl(repository: repo)
        let categoryPolicy = TrafficCategorizationPolicy.load(from: AppConfig.categoryRulesURL)
        let redactionPolicy = HeaderRedactionPolicy()
        let secretScanner = SecretScanner(rules: SecretRuleCatalog.load(from: AppConfig.secretRulesURL))
        let secretRedactionPolicy = SecretRedactionPolicy(scanner: secretScanner)
        let categorizeAndStoreUseCase = CategorizeAndStoreLogUseCaseImpl(
            writer: repo,
            policy: categoryPolicy,
            redactionPolicy: redactionPolicy,
            secretRedactionPolicy: secretRedactionPolicy
        )
        let fetchBenchmarksUseCase = FetchBenchmarksUseCaseImpl(repository: benchmarkRepository)

        let lp = LogProcessor(categorizeAndStore: categorizeAndStoreUseCase)
        let pm = MitmProcessManager(
            logProcessor: lp,
            listenHost: AppConfig.defaultListenHost,
            listenPort: AppConfig.listenPort,
            confdirURL: AppConfig.mitmproxyConfigURL
        )
        logProcessor = lp
        proxyManager = pm

        logListInteractor = LogListInteractor(
            fetchPaginatedLogs: fetchPaginatedLogsUseCase,
            logRepository: repo,
            newLogPublisher: newLogSubject.eraseToAnyPublisher()
        )
        amomaliesInteractor = AnomaliesInteractor(fetchPaginatedLogs: fetchPaginatedLogsUseCase)
        trafficSummaryInteractor = TrafficSummaryInteractor(
            repository: repo,
            newLogPublisher: newLogSubject.eraseToAnyPublisher()
        )
        agentMonitorInteractor = AgentMonitorInteractor(
            repository: repo,
            policyFileURL: AppConfig.allowedHostsURL
        )

        benchmarkInteractor = BenchmarkInteractor(
            appState: self,
            fetchBenchmarksUseCase: fetchBenchmarksUseCase
        )

        dbManager.$startupError
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in
                self?.databaseError = message
            }
            .store(in: &cancellables)

        $selectedTimeRange
            .combineLatest($selectedDimension)
            .debounce(for: .seconds(0.3), scheduler: DispatchQueue.main)
            .sink { [weak self] _, _ in
                self?.benchmarkInteractor.fetchBenchmarks()
            }
            .store(in: &cancellables)

        // Ensure mitmdump is stopped cleanly when the app quits.
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                self?.proxyManager.terminateSynchronously()
            }
            .store(in: &cancellables)

        #if DEBUG
        debugLiveLogFeed = DebugLiveLogFeed.startIfRequested(sending: newLogSubject)
        #endif
    }

    public func fetchBenchmarks() {
        benchmarkInteractor.fetchBenchmarks()
    }

    public func startup() {
        Task {
            _ = await runRetentionCleanup()
            do {
                try await proxyManager.startProxy()
                print("AppState: Proxy started and listening on \(proxyManager.listenAddressDisplay).")
            } catch {
                print("AppState Error: Failed to start proxy: \(error.localizedDescription)")
            }
        }
    }

    public func shutdown() {
        proxyManager.stopProxy()
    }

    @discardableResult
    public func runRetentionCleanup() async -> Int {
        guard databaseError == nil else { return 0 }
        let days = AppConfig.retentionMaxAgeDays
        let maxRows = AppConfig.retentionMaxRowCount
        guard days > 0 || maxRows > 0 else { return 0 }
        do {
            return try await logRepository.applyRetention(maxAgeDays: days, maxRowCount: maxRows)
        } catch {
            print("AppState: Retention cleanup failed: \(error.localizedDescription)")
            return 0
        }
    }
}
