//
//  TrafficCategorizationPolicy.swift
//  SnifLeafApplication
//
//  Data-driven rules that map HTTP requests to a TrafficCategory.
//

import Foundation
import SnifLeafDomain

public struct TrafficCategoryRule: Codable, Equatable, Sendable {
    public let name: String
    public let hostContains: String?
    public let pathContains: String?
    public let urlContains: String?
    public let method: String?
    public let contentTypeContains: String?
    public let category: TrafficCategory

    public init(
        name: String,
        hostContains: String? = nil,
        pathContains: String? = nil,
        urlContains: String? = nil,
        method: String? = nil,
        contentTypeContains: String? = nil,
        category: TrafficCategory
    ) {
        self.name = name
        self.hostContains = hostContains
        self.pathContains = pathContains
        self.urlContains = urlContains
        self.method = method
        self.contentTypeContains = contentTypeContains
        self.category = category
    }

    public func matches(_ log: LogEntry, responseContentType: String?) -> Bool {
        if let methodFilter = method, log.method.caseInsensitiveCompare(methodFilter) != .orderedSame {
            return false
        }
        if let hostPart = hostContains {
            let host = (log.host ?? "").lowercased()
            if !host.contains(hostPart.lowercased()) { return false }
        }
        if let pathPart = pathContains {
            let path = (log.path ?? "").lowercased()
            if !path.contains(pathPart.lowercased()) { return false }
        }
        if let urlPart = urlContains {
            if !log.url.lowercased().contains(urlPart.lowercased()) { return false }
        }
        if let ctPart = contentTypeContains {
            let ct = (responseContentType ?? "").lowercased()
            if !ct.contains(ctPart.lowercased()) { return false }
        }
        return true
    }
}

public struct TrafficCategorizationPolicy: Sendable {
    public let rules: [TrafficCategoryRule]

    public init(rules: [TrafficCategoryRule] = TrafficCategorizationPolicy.defaultRules) {
        self.rules = rules
    }

    /// Loads rules from a JSON file if it exists and is valid, falling back to default rules.
    public static func load(from fileURL: URL?) -> TrafficCategorizationPolicy {
        guard let fileURL,
              FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([TrafficCategoryRule].self, from: data),
              !decoded.isEmpty else {
            return TrafficCategorizationPolicy()
        }
        return TrafficCategorizationPolicy(rules: decoded)
    }

    public static func decodeRules(from jsonData: Data) throws -> [TrafficCategoryRule] {
        try JSONDecoder().decode([TrafficCategoryRule].self, from: jsonData)
    }

    public func category(for log: LogEntry) -> TrafficCategory {
        let contentType = Self.extractContentType(from: log.responseHeaders)
        for rule in rules where rule.matches(log, responseContentType: contentType) {
            return rule.category
        }
        return .others
    }

    private static func extractContentType(from headersJSON: String?) -> String? {
        guard let headersJSON,
              let data = headersJSON.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        for (key, value) in dict where key.caseInsensitiveCompare("Content-Type") == .orderedSame {
            return value as? String
        }
        return nil
    }

    public static let defaultRules: [TrafficCategoryRule] = [
        TrafficCategoryRule(name: "GraphQL endpoint", pathContains: "/graphql", category: .graphql),
        TrafficCategoryRule(name: "OAuth and login", pathContains: "/oauth", category: .auth),
        TrafficCategoryRule(name: "Auth endpoint", pathContains: "/auth", category: .auth),
        TrafficCategoryRule(name: "Login endpoint", pathContains: "/login", category: .auth),
        TrafficCategoryRule(name: "Token endpoint", pathContains: "/token", category: .auth),
        TrafficCategoryRule(name: "WebSocket path", pathContains: "/socket", category: .webSocket),
        TrafficCategoryRule(name: "WebSocket URL", urlContains: "ws://", category: .webSocket),
        TrafficCategoryRule(name: "Secure WebSocket URL", urlContains: "wss://", category: .webSocket),
        TrafficCategoryRule(name: "Video path", urlContains: "video", category: .videoStreaming),
        TrafficCategoryRule(name: "Video content type", contentTypeContains: "video/", category: .videoStreaming),
        TrafficCategoryRule(name: "Audio or image content type", contentTypeContains: "audio/", category: .media),
        TrafficCategoryRule(name: "Image content type", contentTypeContains: "image/", category: .media),
        TrafficCategoryRule(name: "Analytics host", hostContains: "analytics", category: .analytics),
        TrafficCategoryRule(name: "Telemetry path", pathContains: "/telemetry", category: .analytics),
        TrafficCategoryRule(name: "Metrics path", pathContains: "/metrics", category: .analytics),
        TrafficCategoryRule(name: "Static assets", pathContains: "/static/", category: .staticAsset),
        TrafficCategoryRule(name: "Assets path", pathContains: "/assets/", category: .staticAsset),
        TrafficCategoryRule(name: "Email IMAP", urlContains: "imap", category: .email),
        TrafficCategoryRule(name: "Calendar CalDAV", urlContains: "caldav", category: .calendars),
        TrafficCategoryRule(name: "Chat service", urlContains: "chime", category: .callChat),
        TrafficCategoryRule(name: "News", urlContains: "news", category: .newsAndInformation),
        TrafficCategoryRule(name: "JSON API", contentTypeContains: "application/json", category: .api),
        TrafficCategoryRule(name: "API path", pathContains: "/api/", category: .api),
        TrafficCategoryRule(name: "API host", hostContains: "api.", category: .api),
    ]
}
