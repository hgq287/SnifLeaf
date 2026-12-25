//
//  CategorizeAndStoreLogUseCase.swift
//  SnifLeafDomain
//
//  Use case protocol: categorize, redact if enabled, and persist logs.
//

import Foundation

public protocol CategorizeAndStoreLogUseCase: AnyObject {
    func execute(_ log: LogEntry) async throws
    func executeBatch(_ logs: [LogEntry]) async throws
}

public extension CategorizeAndStoreLogUseCase {
    func executeBatch(_ logs: [LogEntry]) async throws {
        for log in logs {
            try await execute(log)
        }
    }
}
