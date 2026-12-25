//
//  LogProcessor.swift
//  Shared
//
//  Serializes log writes so each batch commits in order inside one SQLite transaction.
//

import Foundation
import Combine
import SnifLeafDomain

private actor SerialLogWriter {
    private let useCase: CategorizeAndStoreLogUseCase

    init(useCase: CategorizeAndStoreLogUseCase) {
        self.useCase = useCase
    }

    func writeBatch(_ logs: [LogEntry]) async -> (saved: Int, failed: Int, errorMessage: String?) {
        guard !logs.isEmpty else { return (0, 0, nil) }
        do {
            try await useCase.executeBatch(logs)
            return (logs.count, 0, nil)
        } catch {
            return (0, logs.count, error.localizedDescription)
        }
    }
}

@MainActor
public final class LogProcessor: ObservableObject {
    private let writer: SerialLogWriter

    @Published public private(set) var capturedCount: Int = 0
    @Published public private(set) var failedInsertCount: Int = 0
    @Published public private(set) var lastInsertError: String?

    public init(categorizeAndStore: CategorizeAndStoreLogUseCase) {
        self.writer = SerialLogWriter(useCase: categorizeAndStore)
    }

    public func processBatchNewLogs(_ logEntries: [LogEntry]) async {
        guard !logEntries.isEmpty else { return }
        let outcome = await writer.writeBatch(logEntries)
        capturedCount += outcome.saved
        failedInsertCount += outcome.failed
        if let err = outcome.errorMessage {
            lastInsertError = err
            print("LogProcessor: Failed to store batch of \(logEntries.count) logs: \(err)")
        }
    }

    public func processNewLog(_ logEntry: LogEntry) async {
        await processBatchNewLogs([logEntry])
    }

    public func resetCounters() {
        capturedCount = 0
        failedInsertCount = 0
        lastInsertError = nil
    }
}
