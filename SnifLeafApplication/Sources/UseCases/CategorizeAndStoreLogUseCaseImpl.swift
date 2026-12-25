//
//  CategorizeAndStoreLogUseCaseImpl.swift
//  SnifLeafApplication
//

import Foundation
import SnifLeafDomain

public final class CategorizeAndStoreLogUseCaseImpl: CategorizeAndStoreLogUseCase {
    private let writer: LogEntryWriter
    private let policy: TrafficCategorizationPolicy
    private let redactionPolicy: HeaderRedactionPolicy

    public init(
        writer: LogEntryWriter,
        policy: TrafficCategorizationPolicy = TrafficCategorizationPolicy(),
        redactionPolicy: HeaderRedactionPolicy = HeaderRedactionPolicy()
    ) {
        self.writer = writer
        self.policy = policy
        self.redactionPolicy = redactionPolicy
    }

    public func execute(_ log: LogEntry) async throws {
        let prepared = prepare(log)
        try await writer.append(prepared)
    }

    public func executeBatch(_ logs: [LogEntry]) async throws {
        guard !logs.isEmpty else { return }
        let prepared = logs.map { prepare($0) }
        try await writer.appendBatch(prepared)
    }

    private func prepare(_ log: LogEntry) -> LogEntry {
        var categorized = redactionPolicy.apply(to: log)
        categorized.trafficCategory = policy.category(for: categorized)
        return categorized
    }
}
