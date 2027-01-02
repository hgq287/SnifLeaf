//
//  RustWireModels.swift
//  SnifLeafRustCore
//

import Foundation
import SnifLeafDomain

struct RustEnvelope<T: Decodable>: Decodable {
    let ok: Bool
    let data: T?
    let error: String?
}

struct RustLogEntryDTO: Codable {
    let id: Int64?
    let timestampMs: Int64
    let method: String
    let url: String
    let host: String?
    let path: String?
    let queryParams: String?
    let requestSize: Int64
    let responseSize: Int64
    let statusCode: Int64
    let latency: Double
    let requestHeaders: String?
    let responseHeaders: String?
    let requestBodyBase64: String?
    let responseBodyBase64: String?
    let trafficCategory: String
    let processName: String?
    let processId: Int64?
    let secretFindingsCount: Int64
    let secretFindings: [SecretFinding]

    init(from domain: LogEntry) {
        self.id = domain.id
        self.timestampMs = Int64((domain.timestamp.timeIntervalSince1970 * 1000.0).rounded())
        self.method = domain.method
        self.url = domain.url
        self.host = domain.host
        self.path = domain.path
        self.queryParams = domain.queryParams
        self.requestSize = Int64(domain.requestSize)
        self.responseSize = Int64(domain.responseSize)
        self.statusCode = Int64(domain.statusCode)
        self.latency = domain.latency
        self.requestHeaders = domain.requestHeaders
        self.responseHeaders = domain.responseHeaders
        self.requestBodyBase64 = domain.requestBodyContent?.base64EncodedString()
        self.responseBodyBase64 = domain.responseBodyContent?.base64EncodedString()
        self.trafficCategory = domain.trafficCategory.rawValue
        self.processName = domain.processName
        self.processId = domain.processId.map { Int64($0) }
        self.secretFindingsCount = Int64(domain.secretFindingsCount)
        self.secretFindings = domain.secretFindings
    }

    func toDomain() -> LogEntry {
        LogEntry(
            id: id,
            timestamp: Date(timeIntervalSince1970: Double(timestampMs) / 1000.0),
            method: method,
            url: url,
            host: host,
            path: path,
            queryParams: queryParams,
            requestSize: Int(requestSize),
            responseSize: Int(responseSize),
            statusCode: Int(statusCode),
            latency: latency,
            requestHeaders: requestHeaders,
            responseHeaders: responseHeaders,
            requestBodyContent: requestBodyBase64.flatMap { Data(base64Encoded: $0) },
            responseBodyContent: responseBodyBase64.flatMap { Data(base64Encoded: $0) },
            trafficCategory: TrafficCategory.fromString(trafficCategory),
            processName: processName,
            processId: processId.map { Int($0) },
            secretFindingsCount: Int(secretFindingsCount),
            secretFindings: secretFindings
        )
    }
}

struct RustScanTextRequestDTO: Encodable {
    let text: String
    let location: String
}

struct RustScanTextResponseDTO: Decodable {
    let redactedText: String
    let findings: [SecretFinding]
}

struct RustLogFilterDTO: Encodable {
    let methods: [String]
    let statusClasses: [Int]
    let processName: String?
    let hasSecrets: Bool
    let searchBodies: Bool

    init(from filter: LogQueryFilter) {
        self.methods = filter.methods.map { $0.rawValue }
        self.statusClasses = filter.statusClasses.map { $0.rawValue }
        self.processName = filter.normalizedProcessName
        self.hasSecrets = filter.hasSecrets
        self.searchBodies = filter.searchBodies
    }
}

struct RustLogSortDTO: Encodable {
    let key: String
    let ascending: Bool

    init(from sort: LogSortOrder) {
        self.key = sort.key.rawValue
        self.ascending = sort.ascending
    }
}

struct RustLogCursorDTO: Codable {
    let timestampMs: Int64
    let id: Int64

    init(from cursor: LogPageCursor) {
        self.timestampMs = Int64((cursor.timestamp.timeIntervalSince1970 * 1000.0).rounded())
        self.id = cursor.id
    }

    func toDomain() -> LogPageCursor {
        LogPageCursor(
            timestamp: Date(timeIntervalSince1970: Double(timestampMs) / 1000.0),
            id: id
        )
    }
}

struct RustLogQueryRequestDTO: Encodable {
    let limit: Int
    let offset: Int
    let cursor: RustLogCursorDTO?
    let searchText: String
    let host: String?
    let filter: RustLogFilterDTO
    let sort: RustLogSortDTO
}

struct RustCountQueryRequestDTO: Encodable {
    let searchText: String
    let host: String?
    let filter: RustLogFilterDTO
}

struct RustLogPageDTO: Decodable {
    let items: [RustLogEntryDTO]
    let nextCursor: RustLogCursorDTO?
}

struct RustLogSummaryDTO: Decodable {
    let totalCount: Int
    let successCount: Int
    let redirectCount: Int
    let clientErrorCount: Int
    let serverErrorCount: Int
    let averageLatency: Double

    func toDomain() -> LogSummary {
        LogSummary(
            totalCount: totalCount,
            successCount: successCount,
            redirectCount: redirectCount,
            clientErrorCount: clientErrorCount,
            serverErrorCount: serverErrorCount,
            averageLatency: averageLatency
        )
    }
}

struct RustHostLogCountDTO: Decodable {
    let host: String
    let count: Int
}

struct RustProcessLogCountDTO: Decodable {
    let processName: String
    let count: Int
}

struct RustRetentionPolicyDTO: Encodable {
    let maxAgeDays: Int
    let maxRowCount: Int
    let nowMs: Int64?
}

public struct RustStoreStats: Equatable, Decodable, Sendable {
    public let totalRows: Int
    public let distinctHosts: Int
    public let distinctProcesses: Int
    public let rowsWithSecrets: Int
    public let categoryCounts: [String: Int]
}

struct RustLogEntryOriginalDTO: Codable {
    let logEntryId: Int64
    let url: String
    let requestHeaders: String?
    let responseHeaders: String?
    let requestBodyBase64: String?
    let responseBodyBase64: String?
    let savedAtMs: Int64

    init(from orig: LogEntryOriginal) {
        self.logEntryId = orig.logEntryId
        self.url = orig.url
        self.requestHeaders = orig.requestHeaders
        self.responseHeaders = orig.responseHeaders
        self.requestBodyBase64 = orig.requestBodyContent?.base64EncodedString()
        self.responseBodyBase64 = orig.responseBodyContent?.base64EncodedString()
        self.savedAtMs = Int64((orig.savedAt.timeIntervalSince1970 * 1000.0).rounded())
    }

    func toDomain() -> LogEntryOriginal {
        LogEntryOriginal(
            logEntryId: logEntryId,
            url: url,
            requestHeaders: requestHeaders,
            responseHeaders: responseHeaders,
            requestBodyContent: requestBodyBase64.flatMap { Data(base64Encoded: $0) },
            responseBodyContent: responseBodyBase64.flatMap { Data(base64Encoded: $0) },
            savedAt: Date(timeIntervalSince1970: Double(savedAtMs) / 1000.0)
        )
    }
}
