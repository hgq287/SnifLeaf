//
//  LogQueryFilter.swift
//  SnifLeafDomain
//
//  The method, status, source app, secret, and body search filters of the log list,
//  as plain typed values. No text typed in the UI ever ends up in the SQL.
//

import Foundation

/// A method chip in the log list. "Other" means any method that is not one of the five named ones.
public enum LogMethodFilter: String, CaseIterable, Sendable, Hashable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
    case other = "OTHER"

    /// The methods that have their own chip, in chip order.
    public static let namedMethods: [LogMethodFilter] = [.get, .post, .put, .patch, .delete]

    /// The text shown on the chip.
    public var title: String {
        self == .other ? "Other" : rawValue
    }

    /// Whether a log with this method belongs to the chip. Methods compare without case.
    public func matches(method: String) -> Bool {
        let method = method.uppercased()
        if self == .other {
            return !Self.namedMethods.contains { $0.rawValue == method }
        }
        return rawValue == method
    }
}

/// A status class chip: 2xx, 3xx, 4xx or 5xx.
public enum LogStatusClass: Int, CaseIterable, Sendable, Hashable {
    case success = 2
    case redirect = 3
    case clientError = 4
    case serverError = 5

    /// The status codes in this class, for example 200 up to but not including 300.
    public var codes: Range<Int> {
        (rawValue * 100)..<((rawValue + 1) * 100)
    }

    /// The text shown on the chip, for example "2xx".
    public var title: String { "\(rawValue)xx" }

    public func matches(statusCode: Int) -> Bool {
        codes.contains(statusCode)
    }
}

/// The method, status, source app, secret, and body search options that are turned on.
///
/// Chips in the same group are joined with OR: GET and POST shows both.
/// Separate groups are joined with AND: GET with 4xx shows only GET requests that failed.
/// An empty group does not filter at all, the same as the "All" chip.
public struct LogQueryFilter: Equatable, Sendable {
    public var methods: Set<LogMethodFilter>
    public var statusClasses: Set<LogStatusClass>
    public var processName: String?
    public var hasSecrets: Bool
    public var searchBodies: Bool

    public init(
        methods: Set<LogMethodFilter> = [],
        statusClasses: Set<LogStatusClass> = [],
        processName: String? = nil,
        hasSecrets: Bool = false,
        searchBodies: Bool = false
    ) {
        self.methods = methods
        self.statusClasses = statusClasses
        self.processName = processName
        self.hasSecrets = hasSecrets
        self.searchBodies = searchBodies
    }

    /// No filters turned on: every log shows.
    public static let none = LogQueryFilter()

    /// Trimmed source app filter, or nil when unset or blank.
    public var normalizedProcessName: String? {
        guard let raw = processName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw
    }

    public var isEmpty: Bool {
        methods.isEmpty && statusClasses.isEmpty && normalizedProcessName == nil && !hasSecrets
    }

    /// Turns one method chip on or off.
    public mutating func toggle(_ method: LogMethodFilter) {
        if methods.contains(method) { methods.remove(method) } else { methods.insert(method) }
    }

    /// Turns one status chip on or off.
    public mutating func toggle(_ statusClass: LogStatusClass) {
        if statusClasses.contains(statusClass) { statusClasses.remove(statusClass) } else { statusClasses.insert(statusClass) }
    }

    /// The same rules as the SQL, for logs that arrive live and are never read back from the database.
    public func matches(
        method: String,
        statusCode: Int,
        processName: String? = nil,
        secretFindingsCount: Int = 0
    ) -> Bool {
        let methodOK = methods.isEmpty || methods.contains { $0.matches(method: method) }
        let statusOK = statusClasses.isEmpty || statusClasses.contains { $0.matches(statusCode: statusCode) }
        let appOK: Bool
        if let expected = normalizedProcessName {
            appOK = processName?.caseInsensitiveCompare(expected) == .orderedSame
        } else {
            appOK = true
        }
        let secretsOK = !hasSecrets || secretFindingsCount > 0
        return methodOK && statusOK && appOK && secretsOK
    }
}
