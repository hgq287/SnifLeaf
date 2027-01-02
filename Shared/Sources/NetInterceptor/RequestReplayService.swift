//
//  RequestReplayService.swift
//  Shared
//
//  Builds editable replay drafts from captured logs, strips hop-by-hop headers,
//  and executes HTTP requests only after explicit user confirmation.
//

import Foundation
import SnifLeafDomain

public struct ReplayHeaderItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var value: String

    public init(id: UUID = UUID(), name: String, value: String) {
        self.id = id
        self.name = name
        self.value = value
    }
}

public struct ReplayRequestDraft: Equatable, Sendable {
    public var method: String
    public var urlString: String
    public var headers: [ReplayHeaderItem]
    public var bodyText: String
    public var hadRedactedHeaders: Bool
    public var hadRedactedURL: Bool
    public var hadRedactedBody: Bool
    public var sourceProcessName: String?

    /// True if any part of the captured request (URL, headers, or body) had masked secrets.
    public var hasRedactedValues: Bool {
        hadRedactedHeaders || hadRedactedURL || hadRedactedBody
    }

    /// Human-readable list of captured request parts that had masked secrets.
    public var redactedLocations: [String] {
        var parts: [String] = []
        if hadRedactedURL { parts.append("URL") }
        if hadRedactedHeaders { parts.append("headers") }
        if hadRedactedBody { parts.append("request body") }
        return parts
    }

    /// Live check over the current editable fields so warnings stay accurate while editing.
    public var activeRedactedLocations: [String] {
        var parts: [String] = []
        if Self.containsRedactedPlaceholder(urlString) || hadRedactedURL && urlString == originalCapturedURL {
            parts.append("URL")
        }
        if headers.contains(where: { Self.containsRedactedPlaceholder($0.value) }) {
            parts.append("headers")
        }
        if Self.containsRedactedPlaceholder(bodyText) || hadRedactedBody && bodyText == originalCapturedBody {
            parts.append("request body")
        }
        return parts
    }

    public static func containsRedactedPlaceholder(_ text: String) -> Bool {
        text.lowercased().contains("[redacted")
    }

    private let originalCapturedURL: String
    private let originalCapturedBody: String

    public static let hopByHopHeaders: Set<String> = [
        "content-length",
        "host",
        "connection",
        "proxy-connection",
        "proxy-authorization",
        "transfer-encoding",
        "keep-alive",
        "upgrade",
        "te",
        "trailer",
    ]

    public init(
        method: String,
        urlString: String,
        headers: [ReplayHeaderItem],
        bodyText: String,
        hadRedactedHeaders: Bool = false,
        hadRedactedURL: Bool = false,
        hadRedactedBody: Bool = false,
        sourceProcessName: String? = nil
    ) {
        self.method = method
        self.urlString = urlString
        self.headers = headers
        self.bodyText = bodyText
        self.hadRedactedHeaders = hadRedactedHeaders || headers.contains(where: { Self.containsRedactedPlaceholder($0.value) })
        self.hadRedactedURL = hadRedactedURL || Self.containsRedactedPlaceholder(urlString)
        self.hadRedactedBody = hadRedactedBody || Self.containsRedactedPlaceholder(bodyText)
        self.sourceProcessName = sourceProcessName
        self.originalCapturedURL = urlString
        self.originalCapturedBody = bodyText
    }

    public init(from log: LogEntry) {
        self.method = log.method.uppercased()
        self.urlString = log.url
        self.sourceProcessName = log.processName

        var parsedHeaders: [ReplayHeaderItem] = []
        var sawRedacted = false

        if let rawHeaders = log.requestHeaders,
           let data = rawHeaders.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in dict.keys.sorted(by: { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }) {
                let lower = key.lowercased()
                if lower.hasPrefix(":") || Self.hopByHopHeaders.contains(lower) {
                    continue
                }
                let value = "\(dict[key] ?? "")"
                if value.lowercased().contains("[redacted") {
                    sawRedacted = true
                }
                parsedHeaders.append(ReplayHeaderItem(name: key, value: value))
            }
        }
        let decodedBody: String
        if let data = log.requestBodyContent, let text = String(data: data, encoding: .utf8) {
            decodedBody = text
        } else {
            decodedBody = ""
        }

        let findingLocations = Set(log.secretFindings.map(\.location))
        let sawRedactedURL =
            Self.containsRedactedPlaceholder(log.url)
            || (log.queryParams.map { Self.containsRedactedPlaceholder($0) } ?? false)
            || findingLocations.contains(.url)
        let sawRedactedHeader = sawRedacted || findingLocations.contains(.requestHeader)
        let sawRedactedBody =
            Self.containsRedactedPlaceholder(decodedBody)
            || findingLocations.contains(.requestBody)

        self.headers = parsedHeaders
        self.bodyText = decodedBody
        self.hadRedactedHeaders = sawRedactedHeader
        self.hadRedactedURL = sawRedactedURL
        self.hadRedactedBody = sawRedactedBody
        self.originalCapturedURL = log.url
        self.originalCapturedBody = decodedBody
    }
}

public struct ReplayResponseResult: Equatable, Sendable {
    public let statusCode: Int
    public let latency: Double
    public let responseHeaders: [String: String]
    public let responseBody: Data
    public let requestSize: Int
    public let responseSize: Int
    public let url: String
    public let method: String
    public let timestamp: Date

    public init(
        statusCode: Int,
        latency: Double,
        responseHeaders: [String: String],
        responseBody: Data,
        requestSize: Int,
        responseSize: Int,
        url: String,
        method: String,
        timestamp: Date = Date()
    ) {
        self.statusCode = statusCode
        self.latency = latency
        self.responseHeaders = responseHeaders
        self.responseBody = responseBody
        self.requestSize = requestSize
        self.responseSize = responseSize
        self.url = url
        self.method = method
        self.timestamp = timestamp
    }

    /// Converts the replayed exchange into a LogEntry so the user can save it to SnifLeaf.
    public func toLogEntry(draft: ReplayRequestDraft) -> LogEntry {
        let components = URLComponents(string: url)
        let reqHeadersDict = Dictionary(
            draft.headers
                .map { ($0.name.trimmingCharacters(in: .whitespacesAndNewlines), $0.value) }
                .filter { !$0.0.isEmpty },
            uniquingKeysWith: { _, latest in latest }
        )
        let reqHeadersJSON = Self.encodeHeadersJSON(reqHeadersDict)
        let resHeadersJSON = Self.encodeHeadersJSON(responseHeaders)
        let reqBodyData = draft.bodyText.isEmpty ? nil : draft.bodyText.data(using: .utf8)

        return LogEntry(
            timestamp: timestamp,
            method: method,
            url: url,
            host: components?.host,
            path: components?.path.isEmpty == false ? components?.path : "/",
            queryParams: components?.query,
            requestSize: requestSize,
            responseSize: responseSize,
            statusCode: statusCode,
            latency: latency,
            requestHeaders: reqHeadersJSON,
            responseHeaders: resHeadersJSON,
            requestBodyContent: reqBodyData,
            responseBodyContent: responseBody.isEmpty ? nil : responseBody,
            trafficCategory: .unknown,
            processName: draft.sourceProcessName ?? "SnifLeaf Replay"
        )
    }

    private static func encodeHeadersJSON(_ headers: [String: String]) -> String? {
        guard !headers.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: headers, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return text
    }
}

public enum RequestReplayError: LocalizedError, Equatable {
    case invalidURL(String)
    case unsupportedScheme(String)
    case invalidHTTPResponse

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Invalid URL: \(raw)"
        case .unsupportedScheme(let scheme):
            return "Only http and https URLs can be replayed (got \(scheme))."
        case .invalidHTTPResponse:
            return "The server did not return an HTTP response."
        }
    }
}

public final class RequestReplayService: @unchecked Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let transport: Transport

    public init(transport: @escaping Transport = { request in
        try await URLSession.shared.data(for: request)
    }) {
        self.transport = transport
    }

    public func buildURLRequest(from draft: ReplayRequestDraft) throws -> URLRequest {
        let trimmedURL = draft.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL), let scheme = url.scheme?.lowercased() else {
            throw RequestReplayError.invalidURL(trimmedURL)
        }
        guard scheme == "http" || scheme == "https" else {
            throw RequestReplayError.unsupportedScheme(scheme)
        }

        var request = URLRequest(url: url)
        let method = draft.method.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        request.httpMethod = method.isEmpty ? "GET" : method
        request.timeoutInterval = 30

        for item in draft.headers {
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let lower = name.lowercased()
            if lower.hasPrefix(":") || ReplayRequestDraft.hopByHopHeaders.contains(lower) {
                continue
            }
            request.setValue(item.value, forHTTPHeaderField: name)
        }

        if !draft.bodyText.isEmpty && request.httpMethod != "GET" && request.httpMethod != "HEAD" {
            request.httpBody = draft.bodyText.data(using: .utf8)
        }

        return request
    }

    public func send(_ draft: ReplayRequestDraft) async throws -> ReplayResponseResult {
        let request = try buildURLRequest(from: draft)
        let start = Date()
        let (data, response) = try await transport(request)
        let elapsed = Date().timeIntervalSince(start)

        guard let http = response as? HTTPURLResponse else {
            throw RequestReplayError.invalidHTTPResponse
        }

        var headers: [String: String] = [:]
        for (k, v) in http.allHeaderFields {
            headers["\(k)"] = "\(v)"
        }

        return ReplayResponseResult(
            statusCode: http.statusCode,
            latency: elapsed,
            responseHeaders: headers,
            responseBody: data,
            requestSize: request.httpBody?.count ?? 0,
            responseSize: data.count,
            url: request.url?.absoluteString ?? draft.urlString,
            method: request.httpMethod ?? draft.method,
            timestamp: Date()
        )
    }
}
