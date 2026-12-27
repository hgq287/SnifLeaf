//
//  AllowedHostsPolicy.swift
//  SnifLeafApplication
//
//  Per-app allowed host lists for the AI Agent Monitor.
//  Persists user changes to ~/Library/Application Support/SnifLeaf/allowed-hosts.json.
//

import Foundation

public struct AllowedHostsCatalogFile: Codable, Equatable, Sendable {
    public let version: Int
    public let allowedHostsByApp: [String: [String]]

    public init(version: Int = 1, allowedHostsByApp: [String: [String]]) {
        self.version = version
        self.allowedHostsByApp = allowedHostsByApp
    }
}

public struct AllowedHostsPolicy: Equatable, Sendable {
    /// Canonical lowercase app key -> normalized lowercase allowed hostnames.
    public private(set) var allowedHostsByApp: [String: [String]]

    public static let defaultAllowedHostsByApp: [String: [String]] = [
        "Claude Code": [
            "api.anthropic.com",
            "statsig.anthropic.com",
            "sentry.io",
            "api.github.com",
            "registry.npmjs.org",
        ],
        "Codex": [
            "api.openai.com",
            "chatgpt.com",
            "auth.openai.com",
            "api.github.com",
            "registry.npmjs.org",
        ],
        "Cursor": [
            "api2.cursor.sh",
            "api3.cursor.sh",
            "api.cursor.sh",
            "repo42.cursor.sh",
            "downloads.cursor.com",
            "api.openai.com",
            "api.anthropic.com",
            "api.github.com",
        ],
    ]

    public init(allowedHostsByApp: [String: [String]] = AllowedHostsPolicy.defaultAllowedHostsByApp) {
        var normalized: [String: [String]] = [:]
        for (app, hosts) in allowedHostsByApp {
            let key = Self.canonicalAppName(app)
            normalized[key] = Self.normalizeHosts(hosts)
        }
        self.allowedHostsByApp = normalized
    }

    public static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("SnifLeaf", isDirectory: true)
            .appendingPathComponent("allowed-hosts.json")
    }

    public static func load(from fileURL: URL = defaultFileURL()) -> AllowedHostsPolicy {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(AllowedHostsCatalogFile.self, from: data) else {
            return AllowedHostsPolicy()
        }
        // Merge saved entries on top of defaults so new built-in apps stay covered.
        var merged = defaultAllowedHostsByApp
        for (app, hosts) in decoded.allowedHostsByApp {
            merged[app] = hosts
        }
        return AllowedHostsPolicy(allowedHostsByApp: merged)
    }

    public func save(to fileURL: URL = defaultFileURL()) throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let payload = AllowedHostsCatalogFile(version: 1, allowedHostsByApp: allowedHostsByApp)
        let data = try encoder.encode(payload)
        try data.write(to: fileURL, options: .atomic)
    }

    public func allowedHosts(for appName: String) -> [String] {
        let key = Self.canonicalAppName(appName)
        return allowedHostsByApp[key] ?? []
    }

    public func isAllowed(host: String, for appName: String) -> Bool {
        let normalizedHost = Self.normalizeHost(host)
        guard !normalizedHost.isEmpty else { return true }
        if normalizedHost == "localhost" || normalizedHost == "127.0.0.1" || normalizedHost == "::1" {
            return true
        }
        let allowed = allowedHosts(for: appName)
        return allowed.contains { pattern in
            if pattern.hasPrefix("*.") {
                let suffix = String(pattern.dropFirst(1))
                return normalizedHost.hasSuffix(suffix)
            }
            return normalizedHost == pattern
        }
    }

    public mutating func allow(host: String, for appName: String) {
        let key = Self.canonicalAppName(appName)
        let normalizedHost = Self.normalizeHost(host)
        guard !normalizedHost.isEmpty else { return }
        var list = allowedHostsByApp[key] ?? []
        if !list.contains(normalizedHost) {
            list.append(normalizedHost)
            list.sort()
            allowedHostsByApp[key] = list
        }
    }

    public mutating func remove(host: String, for appName: String) {
        let key = Self.canonicalAppName(appName)
        let normalizedHost = Self.normalizeHost(host)
        guard var list = allowedHostsByApp[key] else { return }
        list.removeAll { $0 == normalizedHost }
        allowedHostsByApp[key] = list
    }

    /// Maps process executable variants (like "Cursor Helper (Plugin)" or "claude") to a clean agent name.
    public static func canonicalAppName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower == "claude" || lower == "claude code" || lower.contains("claude-code") {
            return "Claude Code"
        }
        if lower == "codex" || lower == "codex cli" {
            return "Codex"
        }
        if lower == "cursor" || lower.hasPrefix("cursor helper") {
            return "Cursor"
        }
        return trimmed.isEmpty ? "Unknown App" : trimmed
    }

    private static func normalizeHost(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func normalizeHosts(_ hosts: [String]) -> [String] {
        Array(Set(hosts.map(normalizeHost).filter { !$0.isEmpty })).sorted()
    }
}
