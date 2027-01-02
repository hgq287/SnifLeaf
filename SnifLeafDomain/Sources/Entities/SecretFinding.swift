//
//  SecretFinding.swift
//  SnifLeafDomain
//
//  Metadata for a possible secret detected in a captured request or response.
//  Only masked previews are stored here, never raw secret values.
//

import Foundation

public enum SecretSeverity: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case high
    case medium
    case low

    public var title: String {
        rawValue.capitalized
    }

    public var sortRank: Int {
        switch self {
        case .high: return 0
        case .medium: return 1
        case .low: return 2
        }
    }
}

public enum SecretLocation: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case url
    case requestHeader
    case requestBody
    case responseHeader
    case responseBody

    public var title: String {
        switch self {
        case .url: return "URL"
        case .requestHeader: return "Request Header"
        case .requestBody: return "Request Body"
        case .responseHeader: return "Response Header"
        case .responseBody: return "Response Body"
        }
    }
}

public struct SecretFinding: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let ruleId: String
    public let ruleName: String
    public let severity: SecretSeverity
    public let location: SecretLocation
    /// A short masked preview such as "sk-a...0000", never the full secret.
    public let maskedPreview: String

    public init(
        id: String? = nil,
        ruleId: String,
        ruleName: String,
        severity: SecretSeverity,
        location: SecretLocation,
        maskedPreview: String
    ) {
        self.id = id ?? "\(ruleId):\(location.rawValue):\(maskedPreview)"
        self.ruleId = ruleId
        self.ruleName = ruleName
        self.severity = severity
        self.location = location
        self.maskedPreview = maskedPreview
    }
}

/// Local-only unredacted copy of a log entry when the user opts into keeping originals.
/// Never returned in normal log lists or exported unless explicitly requested.
public struct LogEntryOriginal: Equatable, Sendable {
    public let logEntryId: Int64
    public let url: String
    public let requestHeaders: String?
    public let responseHeaders: String?
    public let requestBodyContent: Data?
    public let responseBodyContent: Data?
    public let savedAt: Date

    public init(
        logEntryId: Int64,
        url: String,
        requestHeaders: String? = nil,
        responseHeaders: String? = nil,
        requestBodyContent: Data? = nil,
        responseBodyContent: Data? = nil,
        savedAt: Date = Date()
    ) {
        self.logEntryId = logEntryId
        self.url = url
        self.requestHeaders = requestHeaders
        self.responseHeaders = responseHeaders
        self.requestBodyContent = requestBodyContent
        self.responseBodyContent = responseBodyContent
        self.savedAt = savedAt
    }
}
