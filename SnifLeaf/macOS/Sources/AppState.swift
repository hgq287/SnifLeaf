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
import SnifLeafRustCore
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
    @Published public var secretsInteractor: SecretsInteractor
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
    @Published public var benchmarkErrorDetail: String?

    private let logRepository: any LogEntryRepository
    private var benchmarkInteractor: BenchmarkInteractor!
    private var cancellables = Set<AnyCancellable>()
    #if DEBUG
    private var debugLiveLogFeed: AnyCancellable?
    #endif

    public init() {
        let dbURL = AppConfig.databaseURL
        let newLogSubject = PassthroughSubject<SnifLeafDomain.LogEntry, Never>()

        let rustStore: RustLogStore?
        var rustStoreError: String?
        do {
            let opened = try RustLogStore(databaseURL: dbURL)
            opened.onLogInserted = { newLogSubject.send($0) }
            rustStore = opened
        } catch {
            rustStore = nil
            rustStoreError = error.localizedDescription
        }

        // The Rust store is the single migration owner.
        // When it opens cleanly, GRDB opens read only for Benchmarks and never migrates or writes.
        // If the Rust store fails to open, GRDB falls back to read/write mode safely.
        let dbManager = GRDBManager.shared
        let repo: any LogEntryRepository
        let writer: any LogEntryWriter
        if let rustStore {
            dbManager.openDatabase(databaseURL: dbURL, readOnly: true)
            repo = rustStore
            writer = rustStore
            self.databaseError = nil
        } else {
            dbManager.openDatabase(databaseURL: dbURL, readOnly: false)
            dbManager.migrateDatabase()
            let fallbackRepo = GRDBLogEntryRepository(manager: dbManager)
            fallbackRepo.onLogInserted = { newLogSubject.send($0) }
            repo = fallbackRepo
            writer = fallbackRepo
            self.databaseError = rustStoreError ?? dbManager.startupError
        }
        self.logRepository = repo

        let benchmarkService = SnifLeafCore.BenchmarkService(dbPool: dbManager.dbPool)
        let benchmarkRepository = GRDBBenchmarkRepository(benchmarkService: benchmarkService)

        let fetchPaginatedLogsUseCase = FetchPaginatedLogsUseCaseImpl(repository: repo)
        let categoryPolicy = TrafficCategorizationPolicy.load(from: AppConfig.categoryRulesURL)
        let redactionPolicy = HeaderRedactionPolicy()
        let secretScanner = SecretScanner(rules: SecretRuleCatalog.load(from: AppConfig.secretRulesURL))
        let secretRedactionPolicy = SecretRedactionPolicy(scanner: secretScanner)
        let categorizeAndStoreUseCase = CategorizeAndStoreLogUseCaseImpl(
            writer: writer,
            policy: categoryPolicy,
            redactionPolicy: redactionPolicy,
            secretRedactionPolicy: secretRedactionPolicy,
            keepOriginalsProvider: { SecretRedactionPolicy.keepOriginalsInDefaults() }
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
        secretsInteractor = SecretsInteractor(
            repository: repo,
            scanner: secretScanner,
            redactionPolicy: secretRedactionPolicy,
            newLogPublisher: newLogSubject.eraseToAnyPublisher()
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
