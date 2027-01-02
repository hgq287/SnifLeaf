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
    private let keepOriginalsProvider: () -> Bool

    public init(
        writer: LogEntryWriter,
        policy: TrafficCategorizationPolicy = TrafficCategorizationPolicy(),
        redactionPolicy: HeaderRedactionPolicy = HeaderRedactionPolicy(),
        secretRedactionPolicy: SecretRedactionPolicy = SecretRedactionPolicy(),
        keepOriginalsProvider: @escaping () -> Bool = { false }
    ) {
        self.writer = writer
        self.policy = policy
        self.redactionPolicy = redactionPolicy
        self.secretRedactionPolicy = secretRedactionPolicy
        self.keepOriginalsProvider = keepOriginalsProvider
    }

    public func execute(_ log: LogEntry) async throws {
        let pair = prepare(log)
        if pair.original != nil {
            try await writer.appendWithOriginals([pair])
        } else {
            try await writer.append(pair.log)
        }
    }

    public func executeBatch(_ logs: [LogEntry]) async throws {
        guard !logs.isEmpty else { return }
        let pairs = logs.map { prepare($0) }
        if pairs.contains(where: { $0.original != nil }) {
            try await writer.appendWithOriginals(pairs)
        } else {
            try await writer.appendBatch(pairs.map(\.log))
        }
    }

    private func prepare(_ log: LogEntry) -> (log: LogEntry, original: LogEntryOriginal?) {
        // Order matters: header redaction first, then secret scan and redaction,
        // then categorization before saving to SQLite.
        let headerRedacted = redactionPolicy.apply(to: log)
        var secretChecked = secretRedactionPolicy.apply(to: headerRedacted)
        secretChecked.trafficCategory = policy.category(for: secretChecked)

        var original: LogEntryOriginal?
        if keepOriginalsProvider(), secretRedactionPolicy.isEnabled, !secretChecked.secretFindings.isEmpty {
            original = LogEntryOriginal(
                logEntryId: log.id ?? 0,
                url: log.url,
                requestHeaders: log.requestHeaders,
                responseHeaders: log.responseHeaders,
                requestBodyContent: log.requestBodyContent,
                responseBodyContent: log.responseBodyContent,
                savedAt: Date()
            )
        }
        return (secretChecked, original)
    }
}
