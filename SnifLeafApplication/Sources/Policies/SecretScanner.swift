//
//  SecretScanner.swift
//  SnifLeafApplication
//
//  Scans captured HTTP exchanges for secret patterns and redacts them before
//  they are written to SQLite. Never returns raw secrets in finding metadata.
//

import Foundation
import SnifLeafDomain
import SnifLeafRustCore

public struct SecretScanTextResult: Equatable, Sendable {
    public let redactedText: String
    public let findings: [SecretFinding]
}

public final class SecretScanner: @unchecked Sendable {
    private struct CompiledRule {
        let rule: SecretRule
        let regex: NSRegularExpression
    }

    public let rules: [SecretRule]
    private let compiledRules: [CompiledRule]
    internal let rustEngine: RustTrafficEngine?
    /// Skip scanning huge bodies to keep ingestion fast.
    public let maxBodyScanBytes: Int

    public init(rules: [SecretRule] = SecretRuleCatalog.load(), maxBodyScanBytes: Int = 512 * 1024) {
        self.rules = rules
        self.maxBodyScanBytes = maxBodyScanBytes
        self.compiledRules = rules.compactMap { rule in
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: []) else {
                return nil
            }
            return CompiledRule(rule: rule, regex: regex)
        }
        if let data = try? JSONEncoder().encode(rules),
           let json = String(data: data, encoding: .utf8) {
            self.rustEngine = try? RustTrafficEngine(
                categoryRulesJSON: nil,
                secretRulesJSON: json,
                maxBodyScanBytes: maxBodyScanBytes
            )
        } else {
            self.rustEngine = nil
        }
    }

    /// Scans a text string for all configured secret rules and returns findings plus a redacted copy.
    public func scan(text: String, location: SecretLocation) -> SecretScanTextResult {
        guard !text.isEmpty, !rules.isEmpty else {
            return SecretScanTextResult(redactedText: text, findings: [])
        }
        if let rustEngine, let result = try? rustEngine.scan(text: text, location: location) {
            return SecretScanTextResult(redactedText: result.redactedText, findings: result.findings)
        }

        var working = text
        var findings: [SecretFinding] = []
        var seenFindingIDs: Set<String> = []

        for compiled in compiledRules {
            let nsWorking = working as NSString
            let fullRange = NSRange(location: 0, length: nsWorking.length)
            let matches = compiled.regex.matches(in: working, options: [], range: fullRange)
            guard !matches.isEmpty else { continue }

            // Record masked findings in forward order.
            for match in matches {
                let rawMatch = nsWorking.substring(with: match.range)
                let masked = Self.maskPreview(rawMatch)
                let finding = SecretFinding(
                    ruleId: compiled.rule.id,
                    ruleName: compiled.rule.name,
                    severity: compiled.rule.severity,
                    location: location,
                    maskedPreview: masked
                )
                if seenFindingIDs.insert(finding.id).inserted {
                    findings.append(finding)
                }
            }

            // Replace matches from right to left so earlier offsets remain valid.
            let mutable = NSMutableString(string: working)
            for match in matches.reversed() {
                let replacement = Self.safeReplacement(
                    for: compiled.rule,
                    matchedText: nsWorking.substring(with: match.range)
                )
                mutable.replaceCharacters(in: match.range, with: replacement)
            }
            working = mutable as String
        }

        return SecretScanTextResult(redactedText: working, findings: findings)
    }

    /// Produces a short non-sensitive preview like "sk-a...0000" or "[redacted]".
    public static func maskPreview(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 else {
            return "[redacted]"
        }
        let prefix = String(trimmed.prefix(4))
        let suffix = String(trimmed.suffix(4))
        return "\(prefix)...\(suffix)"
    }

    /// Keeps JSON/query syntax valid when replacing generic secret assignments.
    private static func safeReplacement(for rule: SecretRule, matchedText: String) -> String {
        if rule.id == "generic-secret-json", let colonRange = matchedText.range(of: ":") {
            let keyPart = matchedText[..<colonRange.upperBound]
            return "\(keyPart) \"\(rule.placeholder)\""
        }
        if rule.id == "generic-secret-form", let eqRange = matchedText.range(of: "=") {
            let keyPart = matchedText[..<eqRange.upperBound]
            return "\(keyPart)\(rule.placeholder)"
        }
        return rule.placeholder
    }
}

public struct SecretRedactionPolicy: Sendable {
    public static let userDefaultsKey = "snifleaf.privacy.redactSecretsBeforeSaving"
    public static let keepOriginalsUserDefaultsKey = "snifleaf.privacy.keepSecretOriginals"

    public static func keepOriginalsInDefaults(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: keepOriginalsUserDefaultsKey)
    }

    public let scanner: SecretScanner
    private let isEnabledProvider: @Sendable () -> Bool

    public init(
        scanner: SecretScanner = SecretScanner(),
        isEnabled: @escaping @Sendable () -> Bool = { SecretRedactionPolicy.isEnabledInDefaults() }
    ) {
        self.scanner = scanner
        self.isEnabledProvider = isEnabled
    }

    public static func isEnabledInDefaults(_ defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: userDefaultsKey) == nil {
            return true
        }
        return defaults.bool(forKey: userDefaultsKey)
    }

    public var isEnabled: Bool {
        isEnabledProvider()
    }

    /// Scans the log entry for secret findings. When redaction is enabled (default),
    /// replaces matched secret values in URL, query params, headers, and UTF-8 bodies
    /// before the entry is saved to SQLite.
    public func apply(to log: LogEntry) -> LogEntry {
        if let rustEngine = scanner.rustEngine,
           let processed = try? rustEngine.redactLog(log, redactSecrets: isEnabled, redactHeaders: false) {
            return processed
        }
        var allFindings: [SecretFinding] = []
        var seenIDs: Set<String> = []

        func appendUnique(_ items: [SecretFinding]) {
            for item in items where seenIDs.insert(item.id).inserted {
                allFindings.append(item)
            }
        }

        let urlResult = scanner.scan(text: log.url, location: .url)
        appendUnique(urlResult.findings)

        let queryResult = log.queryParams.map { scanner.scan(text: $0, location: .url) }
        if let queryResult { appendUnique(queryResult.findings) }

        let reqHeadersResult = log.requestHeaders.map { scanner.scan(text: $0, location: .requestHeader) }
        if let reqHeadersResult { appendUnique(reqHeadersResult.findings) }

        let resHeadersResult = log.responseHeaders.map { scanner.scan(text: $0, location: .responseHeader) }
        if let resHeadersResult { appendUnique(resHeadersResult.findings) }

        let reqBodyResult = scanBody(log.requestBodyContent, location: .requestBody)
        if let reqBodyResult { appendUnique(reqBodyResult.findings) }

        let resBodyResult = scanBody(log.responseBodyContent, location: .responseBody)
        if let resBodyResult { appendUnique(resBodyResult.findings) }

        // Keep any existing findings if already scanned.
        appendUnique(log.secretFindings)

        let shouldRedact = isEnabled
        let finalURL = shouldRedact ? urlResult.redactedText : log.url
        let finalQuery = shouldRedact ? (queryResult?.redactedText ?? log.queryParams) : log.queryParams
        let finalReqHeaders = shouldRedact ? (reqHeadersResult?.redactedText ?? log.requestHeaders) : log.requestHeaders
        let finalResHeaders = shouldRedact ? (resHeadersResult?.redactedText ?? log.responseHeaders) : log.responseHeaders
        let finalReqBody = shouldRedact ? (reqBodyResult?.data ?? log.requestBodyContent) : log.requestBodyContent
        let finalResBody = shouldRedact ? (resBodyResult?.data ?? log.responseBodyContent) : log.responseBodyContent

        return LogEntry(
            id: log.id,
            timestamp: log.timestamp,
            method: log.method,
            url: finalURL,
            host: log.host,
            path: log.path,
            queryParams: finalQuery,
            requestSize: log.requestSize,
            responseSize: log.responseSize,
            statusCode: log.statusCode,
            latency: log.latency,
            requestHeaders: finalReqHeaders,
            responseHeaders: finalResHeaders,
            requestBodyContent: finalReqBody,
            responseBodyContent: finalResBody,
            trafficCategory: log.trafficCategory,
            processName: log.processName,
            processId: log.processId,
            secretFindingsCount: allFindings.count,
            secretFindings: allFindings
        )
    }

    private func scanBody(_ data: Data?, location: SecretLocation) -> (data: Data, findings: [SecretFinding])? {
        guard let data, !data.isEmpty, data.count <= scanner.maxBodyScanBytes else { return nil }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let result = scanner.scan(text: text, location: location)
        guard !result.findings.isEmpty else { return nil }
        let redactedData = result.redactedText.data(using: .utf8) ?? data
        return (redactedData, result.findings)
    }
}
