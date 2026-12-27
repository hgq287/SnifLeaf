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
    private let secretRedactionPolicy: SecretRedactionPolicy

    public init(
        writer: LogEntryWriter,
        policy: TrafficCategorizationPolicy = TrafficCategorizationPolicy(),
        redactionPolicy: HeaderRedactionPolicy = HeaderRedactionPolicy(),
        secretRedactionPolicy: SecretRedactionPolicy = SecretRedactionPolicy()
    ) {
        self.writer = writer
        self.policy = policy
        self.redactionPolicy = redactionPolicy
        self.secretRedactionPolicy = secretRedactionPolicy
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
        // Order matters: header redaction first, then secret scan and redaction,
        // then categorization before saving to SQLite.
        let headerRedacted = redactionPolicy.apply(to: log)
        var secretChecked = secretRedactionPolicy.apply(to: headerRedacted)
        secretChecked.trafficCategory = policy.category(for: secretChecked)
        return secretChecked
    }
}
