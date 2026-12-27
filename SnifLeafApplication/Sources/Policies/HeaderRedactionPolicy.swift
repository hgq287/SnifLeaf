//
//  HeaderRedactionPolicy.swift
//  SnifLeafApplication
//
//  Redacts sensitive header values before captured logs are stored on disk.
//

import Foundation
import SnifLeafDomain

public struct HeaderRedactionPolicy: Sendable {
    public static let redactedPlaceholder = "[redacted]"
    public static let userDefaultsKey = "snifleaf.privacy.redactSensitiveHeaders"

    public static let defaultSensitiveHeaderNames: Set<String> = [
        "authorization",
        "proxy-authorization",
        "cookie",
        "set-cookie",
    ]

    public let sensitiveHeaderNames: Set<String>
    private let isEnabledProvider: @Sendable () -> Bool

    public init(
        sensitiveHeaderNames: Set<String> = HeaderRedactionPolicy.defaultSensitiveHeaderNames,
        isEnabled: @escaping @Sendable () -> Bool = { HeaderRedactionPolicy.isEnabledInDefaults() }
    ) {
        self.sensitiveHeaderNames = Set(sensitiveHeaderNames.map { $0.lowercased() })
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

    public func apply(to log: LogEntry) -> LogEntry {
        guard isEnabled else { return log }
        return LogEntry(
            id: log.id,
            timestamp: log.timestamp,
            method: log.method,
            url: log.url,
            host: log.host,
            path: log.path,
            queryParams: log.queryParams,
            requestSize: log.requestSize,
            responseSize: log.responseSize,
            statusCode: log.statusCode,
            latency: log.latency,
            requestHeaders: redactHeadersJSON(log.requestHeaders),
            responseHeaders: redactHeadersJSON(log.responseHeaders),
            requestBodyContent: log.requestBodyContent,
            responseBodyContent: log.responseBodyContent,
            trafficCategory: log.trafficCategory,
            processName: log.processName,
            processId: log.processId,
            secretFindingsCount: log.secretFindingsCount,
            secretFindings: log.secretFindings
        )
    }

    public func redactHeadersJSON(_ jsonString: String?) -> String? {
        guard let jsonString, !jsonString.isEmpty,
              let data = jsonString.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              var dict = object as? [String: Any] else {
            return jsonString
        }

        var changed = false
        for key in Array(dict.keys) {
            if sensitiveHeaderNames.contains(key.lowercased()) {
                dict[key] = Self.redactedPlaceholder
                changed = true
            }
        }
        guard changed,
              let output = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
              let encoded = String(data: output, encoding: .utf8) else {
            return jsonString
        }
        return encoded
    }
}
