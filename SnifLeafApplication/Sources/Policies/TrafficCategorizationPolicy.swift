//
//  TrafficCategorizationPolicy.swift
//  SnifLeafApplication
//
//  Data-driven rules that map HTTP requests to a TrafficCategory.
//  Loads defaults from bundled category-rules.json with optional user override.
//

import Foundation
import SnifLeafDomain
import SnifLeafRustCore

public struct TrafficCategoryRuleCatalog: Codable, Equatable, Sendable {
    public let version: Int
    public let rules: [TrafficCategoryRule]

    public init(version: Int = 1, rules: [TrafficCategoryRule]) {
        self.version = version
        self.rules = rules
    }
}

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

private final class ApplicationBundleToken {}

public struct TrafficCategorizationPolicy: Sendable {
    public let rules: [TrafficCategoryRule]
    private let rustEngine: RustTrafficEngine?

    public init(rules: [TrafficCategoryRule] = TrafficCategorizationPolicy.bundledOrDefaultRules()) {
        self.rules = rules
        if let data = try? JSONEncoder().encode(rules),
           let json = String(data: data, encoding: .utf8) {
            self.rustEngine = try? RustTrafficEngine(categoryRulesJSON: json, secretRulesJSON: nil)
        } else {
            self.rustEngine = nil
        }
    }

    /// Loads rules from a user override JSON file if present and valid,
    /// otherwise loads bundled category-rules.json or falls back to built-in rules.
    public static func load(from fileURL: URL?) -> TrafficCategorizationPolicy {
        if let fileURL,
           FileManager.default.fileExists(atPath: fileURL.path),
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? decodeRules(from: data),
           !decoded.isEmpty {
            return TrafficCategorizationPolicy(rules: decoded)
        }
        return TrafficCategorizationPolicy(rules: bundledOrDefaultRules())
    }

    public static func decodeRules(from jsonData: Data) throws -> [TrafficCategoryRule] {
        let decoder = JSONDecoder()
        if let catalog = try? decoder.decode(TrafficCategoryRuleCatalog.self, from: jsonData) {
            return catalog.rules
        }
        return try decoder.decode([TrafficCategoryRule].self, from: jsonData)
    }

    public static func bundledOrDefaultRules() -> [TrafficCategoryRule] {
        for bundle in [Bundle(for: ApplicationBundleToken.self), Bundle.main] {
            if let url = bundle.url(forResource: "category-rules", withExtension: "json", subdirectory: "Rules")
                ?? bundle.url(forResource: "category-rules", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let decoded = try? decodeRules(from: data),
               !decoded.isEmpty {
                return decoded
            }
        }
        return defaultRules
    }

    public func category(for log: LogEntry) -> TrafficCategory {
        if let rustEngine, let matched = try? rustEngine.categorize(log) {
            return matched
        }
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
        TrafficCategoryRule(name: "Audio content type", contentTypeContains: "audio/", category: .media),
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
