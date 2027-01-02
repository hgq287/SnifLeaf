//
//  LogEntryWriter.swift
//  SnifLeafDomain
//
//  Port: narrow interface for log ingestion (used by Shared/LogProcessor).
//

import Foundation

public protocol LogEntryWriter: AnyObject {
    func append(_ log: LogEntry) async throws
    func appendBatch(_ logs: [LogEntry]) async throws
    func appendWithOriginals(_ pairs: [(log: LogEntry, original: LogEntryOriginal?)]) async throws
}

public extension LogEntryWriter {
    func appendWithOriginals(_ pairs: [(log: LogEntry, original: LogEntryOriginal?)]) async throws {
        try await appendBatch(pairs.map(\.log))
    }
}
