//
//  RustLogStore.swift
//  SnifLeafRustCore
//
//  Thread-safe SQLite LogEntryRepository and LogEntryWriter backed by snifleaf-core.
//

@_implementationOnly import CSnifLeafCore
import Foundation
import SnifLeafDomain

public final class RustLogStore: LogEntryRepository, LogEntryWriter, @unchecked Sendable {
    private let handle: OpaquePointer
    private let queue = DispatchQueue(label: "com.snifleaf.rust.logstore", qos: .userInitiated)
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    /// Optional callback invoked on the main actor when a new log row is persisted.
    public var onLogInserted: ((LogEntry) -> Void)?

    public init(databasePath: String) throws {
        var errorPtr: UnsafeMutablePointer<CChar>?
        let opened = databasePath.withCString { pathPtr in
            snifleaf_store_open(pathPtr, &errorPtr)
        }
        if let errorPtr {
            defer { snifleaf_string_free(errorPtr) }
            let message = String(cString: errorPtr)
            if let opened { snifleaf_store_free(opened) }
            throw RustCoreError.ffiError(message)
        }
        guard let opened else {
            throw RustCoreError.nullHandle("Failed to open Rust SQLite store at \(databasePath).")
        }
        self.handle = opened
    }

    public convenience init(databaseURL: URL) throws {
        try self.init(databasePath: databaseURL.path)
    }

    public static func inMemory() throws -> RustLogStore {
        try RustLogStore(databasePath: ":memory:")
    }

    deinit {
        snifleaf_store_free(handle)
    }

    // MARK: - LogEntryRepository

    public func fetchLogs(
        limit: Int,
        offset: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> [LogEntry] {
        try await fetchLogs(
            limit: limit,
            cursor: nil,
            offset: offset,
            searchText: searchText,
            host: host,
            filter: filter,
            sort: sort
        )
    }

    public func fetchLogs(
        limit: Int,
        cursor: LogPageCursor?,
        offset: Int,
        searchText: String,
        host: String?,
        filter: LogQueryFilter,
        sort: LogSortOrder
    ) async throws -> [LogEntry] {
        try await runOnQueue {
            let req = RustLogQueryRequestDTO(
                limit: limit,
                offset: offset,
                cursor: cursor.map { RustLogCursorDTO(from: $0) },
                searchText: searchText,
                host: host,
                filter: RustLogFilterDTO(from: filter),
                sort: RustLogSortDTO(from: sort)
            )
            let json = try self.encodeJSON(req)
            let page: RustLogPageDTO = try self.callJSONFFI {
                json.withCString { snifleaf_store_fetch_logs_json(self.handle, $0) }
            }
            return page.items.map { $0.toDomain() }
        }
    }

    public func fetchLog(by id: Int64) async throws -> LogEntry? {
        try await runOnQueue {
            let dto: RustLogEntryDTO? = try self.callOptionalJSONFFI {
                snifleaf_store_fetch_log_by_id_json(self.handle, id)
            }
            return dto?.toDomain()
        }
    }

    public func fetchLogs(ids: [Int64]) async throws -> [LogEntry] {
        guard !ids.isEmpty else { return [] }
        return try await runOnQueue {
            let json = try self.encodeJSON(ids)
            let dtos: [RustLogEntryDTO] = try self.callJSONFFI {
                json.withCString { snifleaf_store_fetch_logs_by_ids_json(self.handle, $0) }
            }
            return dtos.map { $0.toDomain() }
        }
    }

    public func fetchLogsCount(searchText: String, host: String?, filter: LogQueryFilter) async throws -> Int {
        try await runOnQueue {
            let req = RustCountQueryRequestDTO(
                searchText: searchText,
                host: host,
                filter: RustLogFilterDTO(from: filter)
            )
            let json = try self.encodeJSON(req)
            return try self.callJSONFFI {
                json.withCString { snifleaf_store_count_json(self.handle, $0) }
            }
        }
    }

    public func fetchLogSummary() async throws -> LogSummary {
        try await runOnQueue {
            let dto: RustLogSummaryDTO = try self.callJSONFFI {
                snifleaf_store_summary_json(self.handle)
            }
            return dto.toDomain()
        }
    }

    public func fetchTopHosts(limit: Int) async throws -> [HostLogCount] {
        try await runOnQueue {
            let rows: [RustHostLogCountDTO] = try self.callJSONFFI {
                snifleaf_store_top_hosts_json(self.handle, Int64(limit))
            }
            return rows.map { HostLogCount(host: $0.host, count: $0.count) }
        }
    }

    public func fetchTopProcesses(limit: Int) async throws -> [ProcessLogCount] {
        try await runOnQueue {
            let rows: [RustProcessLogCountDTO] = try self.callJSONFFI {
                snifleaf_store_top_processes_json(self.handle, Int64(limit))
            }
            return rows.map { ProcessLogCount(processName: $0.processName, count: $0.count) }
        }
    }

    public func insert(_ log: LogEntry) async throws {
        let saved: LogEntry = try await runOnQueue {
            let dto = RustLogEntryDTO(from: log)
            let json = try self.encodeJSON(dto)
            let savedDTO: RustLogEntryDTO = try self.callJSONFFI {
                json.withCString { snifleaf_store_insert_json(self.handle, $0) }
            }
            return savedDTO.toDomain()
        }
        if let onLogInserted {
            await MainActor.run { onLogInserted(saved) }
        }
    }

    public func insertBatch(_ logs: [LogEntry]) async throws {
        guard !logs.isEmpty else { return }
        let savedLogs: [LogEntry] = try await runOnQueue {
            let dtos = logs.map { RustLogEntryDTO(from: $0) }
            let json = try self.encodeJSON(dtos)
            let savedDTOs: [RustLogEntryDTO] = try self.callJSONFFI {
                json.withCString { snifleaf_store_insert_batch_json(self.handle, $0) }
            }
            return savedDTOs.map { $0.toDomain() }
        }
        if let onLogInserted {
            await MainActor.run {
                for saved in savedLogs {
                    onLogInserted(saved)
                }
            }
        }
    }

    public func deleteLogs(ids: [Int64]) async throws -> [LogEntry] {
        guard !ids.isEmpty else { return [] }
        return try await runOnQueue {
            let json = try self.encodeJSON(ids)
            let deleted: [RustLogEntryDTO] = try self.callJSONFFI {
                json.withCString { snifleaf_store_delete_logs_json(self.handle, $0) }
            }
            return deleted.map { $0.toDomain() }
        }
    }

    public func restoreLogs(_ logs: [LogEntry]) async throws {
        guard !logs.isEmpty else { return }
        try await runOnQueue {
            let dtos = logs.map { RustLogEntryDTO(from: $0) }
            let json = try self.encodeJSON(dtos)
            let _: Bool = try self.callJSONFFI {
                json.withCString { snifleaf_store_restore_logs_json(self.handle, $0) }
            }
        }
    }

    public func deleteAllLogEntries() async throws {
        try await runOnQueue {
            let _: Bool = try self.callJSONFFI {
                snifleaf_store_delete_all_json(self.handle)
            }
        }
    }

    public func applyRetention(maxAgeDays: Int, maxRowCount: Int) async throws -> Int {
        try await applyRetention(maxAgeDays: maxAgeDays, maxRowCount: maxRowCount, now: nil)
    }

    public func applyRetention(maxAgeDays: Int, maxRowCount: Int, now: Date?) async throws -> Int {
        try await runOnQueue {
            let policy = RustRetentionPolicyDTO(
                maxAgeDays: maxAgeDays,
                maxRowCount: maxRowCount,
                nowMs: now.map { Int64(($0.timeIntervalSince1970 * 1000.0).rounded()) }
            )
            let json = try self.encodeJSON(policy)
            return try self.callJSONFFI {
                json.withCString { snifleaf_store_apply_retention_json(self.handle, $0) }
            }
        }
    }

    public func fetchStats() async throws -> RustStoreStats {
        try await runOnQueue {
            try self.callJSONFFI {
                snifleaf_store_stats_json(self.handle)
            }
        }
    }

    // MARK: - LogEntryWriter

    public func append(_ log: LogEntry) async throws {
        try await insert(log)
    }

    public func appendBatch(_ logs: [LogEntry]) async throws {
        try await insertBatch(logs)
    }

    public func appendWithOriginals(_ pairs: [(log: LogEntry, original: LogEntryOriginal?)]) async throws {
        guard !pairs.isEmpty else { return }
        let savedLogs: [LogEntry] = try await runOnQueue {
            let dtos = pairs.map { RustLogEntryDTO(from: $0.log) }
            let json = try self.encodeJSON(dtos)
            let savedDTOs: [RustLogEntryDTO] = try self.callJSONFFI {
                json.withCString { snifleaf_store_insert_batch_json(self.handle, $0) }
            }
            for (index, savedDTO) in savedDTOs.enumerated() {
                guard index < pairs.count,
                      let orig = pairs[index].original,
                      let assignedId = savedDTO.id else { continue }
                let keyed = LogEntryOriginal(
                    logEntryId: assignedId,
                    url: orig.url,
                    requestHeaders: orig.requestHeaders,
                    responseHeaders: orig.responseHeaders,
                    requestBodyContent: orig.requestBodyContent,
                    responseBodyContent: orig.responseBodyContent,
                    savedAt: orig.savedAt
                )
                let origJSON = try self.encodeJSON(RustLogEntryOriginalDTO(from: keyed))
                let _: Bool = try self.callJSONFFI {
                    origJSON.withCString { snifleaf_store_save_original_json(self.handle, $0) }
                }
            }
            return savedDTOs.map { $0.toDomain() }
        }
        if let onLogInserted {
            await MainActor.run {
                for saved in savedLogs {
                    onLogInserted(saved)
                }
            }
        }
    }

    public func saveOriginal(_ original: LogEntryOriginal) async throws {
        try await runOnQueue {
            let json = try self.encodeJSON(RustLogEntryOriginalDTO(from: original))
            let _: Bool = try self.callJSONFFI {
                json.withCString { snifleaf_store_save_original_json(self.handle, $0) }
            }
        }
    }

    public func fetchOriginal(for logId: Int64) async throws -> LogEntryOriginal? {
        try await runOnQueue {
            let dto: RustLogEntryOriginalDTO? = try self.callOptionalJSONFFI {
                snifleaf_store_fetch_original_json(self.handle, logId)
            }
            return dto?.toDomain()
        }
    }

    public func deleteAllOriginals() async throws -> Int {
        try await runOnQueue {
            try self.callJSONFFI {
                snifleaf_store_delete_all_originals_json(self.handle)
            }
        }
    }

    // MARK: - Internal helpers

    private func runOnQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: try work())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        guard let str = String(data: data, encoding: .utf8) else {
            throw RustCoreError.invalidUTF8
        }
        return str
    }

    private func callJSONFFI<T: Decodable>(_ call: () -> UnsafeMutablePointer<CChar>?) throws -> T {
        guard let rawPtr = call() else {
            throw RustCoreError.ffiError("Rust FFI returned a null response pointer.")
        }
        defer { snifleaf_string_free(rawPtr) }
        guard let data = String(cString: rawPtr).data(using: .utf8) else {
            throw RustCoreError.invalidUTF8
        }
        let envelope: RustEnvelope<T>
        do {
            envelope = try decoder.decode(RustEnvelope<T>.self, from: data)
        } catch {
            throw RustCoreError.decodingFailed(error.localizedDescription)
        }
        guard envelope.ok else {
            throw RustCoreError.ffiError(envelope.error ?? "Unknown Rust store error.")
        }
        guard let payload = envelope.data else {
            throw RustCoreError.decodingFailed("Missing data payload in Rust store response.")
        }
        return payload
    }

    private func callOptionalJSONFFI<T: Decodable>(_ call: () -> UnsafeMutablePointer<CChar>?) throws -> T? {
        guard let rawPtr = call() else {
            throw RustCoreError.ffiError("Rust FFI returned a null response pointer.")
        }
        defer { snifleaf_string_free(rawPtr) }
        guard let data = String(cString: rawPtr).data(using: .utf8) else {
            throw RustCoreError.invalidUTF8
        }
        let envelope: RustEnvelope<T>
        do {
            envelope = try decoder.decode(RustEnvelope<T>.self, from: data)
        } catch {
            throw RustCoreError.decodingFailed(error.localizedDescription)
        }
        guard envelope.ok else {
            throw RustCoreError.ffiError(envelope.error ?? "Unknown Rust store error.")
        }
        return envelope.data
    }
}
