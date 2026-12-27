//
//  SecretRuleCatalog.swift
//  SnifLeafApplication
//
//  Data-driven secret detection rules loaded from bundled secret-rules.json
//  with optional user override in Application Support.
//

import Foundation
import SnifLeafDomain

public struct SecretRule: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let pattern: String
    public let severity: SecretSeverity
    public let placeholder: String
    public let positiveExamples: [String]
    public let negativeExamples: [String]

    public init(
        id: String,
        name: String,
        pattern: String,
        severity: SecretSeverity,
        placeholder: String,
        positiveExamples: [String] = [],
        negativeExamples: [String] = []
    ) {
        self.id = id
        self.name = name
        self.pattern = pattern
        self.severity = severity
        self.placeholder = placeholder
        self.positiveExamples = positiveExamples
        self.negativeExamples = negativeExamples
    }
}

public struct SecretRuleCatalogFile: Codable, Equatable, Sendable {
    public let version: Int
    public let rules: [SecretRule]

    public init(version: Int = 1, rules: [SecretRule]) {
        self.version = version
        self.rules = rules
    }
}

private final class SecretCatalogBundleToken {}

public enum SecretRuleCatalog {
    public static func load(from overrideURL: URL? = nil) -> [SecretRule] {
        if let overrideURL,
           FileManager.default.fileExists(atPath: overrideURL.path),
           let data = try? Data(contentsOf: overrideURL),
           let decoded = try? decodeRules(from: data),
           !decoded.isEmpty {
            return decoded
        }
        return bundledOrDefaultRules()
    }

    public static func decodeRules(from data: Data) throws -> [SecretRule] {
        let decoder = JSONDecoder()
        if let wrapped = try? decoder.decode(SecretRuleCatalogFile.self, from: data) {
            return wrapped.rules
        }
        return try decoder.decode([SecretRule].self, from: data)
    }

    public static func bundledOrDefaultRules() -> [SecretRule] {
        for bundle in [Bundle(for: SecretCatalogBundleToken.self), Bundle.main] {
            if let url = bundle.url(forResource: "secret-rules", withExtension: "json", subdirectory: "Rules")
                ?? bundle.url(forResource: "secret-rules", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let decoded = try? decodeRules(from: data),
               !decoded.isEmpty {
                return decoded
            }
        }
        return fallbackRules
    }

    public static let fallbackRules: [SecretRule] = [
        SecretRule(
            id: "anthropic-api-key",
            name: "Anthropic API Key",
            pattern: "sk-ant-[A-Za-z0-9_-]{20,}",
            severity: .high,
            placeholder: "[redacted:anthropic-api-key]"
        ),
        SecretRule(
            id: "openai-api-key",
            name: "OpenAI API Key",
            pattern: "sk-(?:proj-|svcacct-|live-|test-)?[A-Za-z0-9_-]{24,}",
            severity: .high,
            placeholder: "[redacted:openai-api-key]"
        ),
        SecretRule(
            id: "xai-api-key",
            name: "xAI API Key",
            pattern: "xai-[A-Za-z0-9_-]{24,}",
            severity: .high,
            placeholder: "[redacted:xai-api-key]"
        ),
        SecretRule(
            id: "github-classic-pat",
            name: "GitHub Personal Access Token",
            pattern: "gh[pousr]_[A-Za-z0-9]{36}",
            severity: .high,
            placeholder: "[redacted:github-token]"
        ),
        SecretRule(
            id: "github-fine-grained-pat",
            name: "GitHub Fine-Grained Token",
            pattern: "github_pat_[A-Za-z0-9_]{22,}",
            severity: .high,
            placeholder: "[redacted:github-fine-grained-token]"
        ),
        SecretRule(
            id: "aws-access-key-id",
            name: "AWS Access Key ID",
            pattern: "(?:AKIA|ASIA)[0-9A-Z]{16}",
            severity: .high,
            placeholder: "[redacted:aws-access-key-id]"
        ),
        SecretRule(
            id: "slack-token",
            name: "Slack Token",
            pattern: "xox[bporas]-[0-9A-Za-z-]{16,}",
            severity: .high,
            placeholder: "[redacted:slack-token]"
        ),
        SecretRule(
            id: "bearer-jwt",
            name: "Bearer JWT Token",
            pattern: "Bearer\\s+eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}",
            severity: .medium,
            placeholder: "Bearer [redacted:jwt]"
        ),
        SecretRule(
            id: "pem-private-key",
            name: "Private Key Block",
            pattern: "-----BEGIN (?:RSA |EC |OPENSSH |DSA |ENCRYPTED )?PRIVATE KEY-----",
            severity: .high,
            placeholder: "[redacted:private-key]"
        ),
        SecretRule(
            id: "generic-secret-json",
            name: "JSON Secret Field",
            pattern: "\"(?:api_key|apiKey|client_secret|clientSecret|access_token|accessToken|refresh_token|password|secret)\"\\s*:\\s*\"(?![\\[])[^\"\\s]{8,}\"",
            severity: .medium,
            placeholder: "[redacted:secret-field]"
        ),
        SecretRule(
            id: "generic-secret-form",
            name: "Query or Form Secret",
            pattern: "(?:^|[?&])(?:api_key|client_secret|access_token|refresh_token|password|secret)=(?![\\[])[^&\\s]{8,}",
            severity: .medium,
            placeholder: "[redacted:secret-param]"
        ),
    ]
}
