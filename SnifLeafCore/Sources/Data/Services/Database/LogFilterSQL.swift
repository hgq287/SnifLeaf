//
//  LogFilterSQL.swift
//  SnifLeafCore
//
//  Turns the method, status, source app, and secret chips into one SQL WHERE condition.
//

import Foundation
import GRDB
import SnifLeafDomain

/// Builds the SQL for a LogQueryFilter.
///
/// Only fixed column names and "?" placeholders go into the SQL text. The values are the raw
/// values of the typed chips, passed as arguments, so nothing typed by the user is ever part
/// of the SQL. The order of the terms is fixed (chip order), so the same filter always gives
/// the same SQL, which keeps the tests simple.
public enum LogFilterSQL {
    /// A WHERE condition and the values for its placeholders, in order.
    public struct Clause: Equatable {
        public let sql: String
        public let arguments: [DatabaseValue]

        public var statementArguments: StatementArguments {
            StatementArguments(arguments)
        }
    }

    static let methodColumn = "\"method\""
    static let statusColumn = "\"statusCode\""
    static let processNameColumn = "\"processName\""
    static let secretFindingsCountColumn = "\"secretFindingsCount\""

    /// The condition for the filter, or nil when no chip is on and nothing should be filtered.
    public static func clause(for filter: LogQueryFilter) -> Clause? {
        var parts: [String] = []
        var arguments: [DatabaseValue] = []

        if let method = methodClause(filter.methods) {
            parts.append(method.sql)
            arguments += method.arguments
        }
        if let status = statusClause(filter.statusClasses) {
            parts.append(status.sql)
            arguments += status.arguments
        }
        if let app = processNameClause(filter.normalizedProcessName) {
            parts.append(app.sql)
            arguments += app.arguments
        }
        if filter.hasSecrets {
            parts.append("\(secretFindingsCountColumn) > 0")
        }
        guard !parts.isEmpty else { return nil }
        return Clause(sql: parts.joined(separator: " AND "), arguments: arguments)
    }

    // Named methods become one IN list. "Other" means the method is none of the named ones.
    // Methods are compared in upper case, so a stored "get" still counts as GET.
    static func methodClause(_ methods: Set<LogMethodFilter>) -> Clause? {
        guard !methods.isEmpty else { return nil }
        let named = LogMethodFilter.namedMethods.filter { methods.contains($0) }
        var terms: [String] = []
        var arguments: [DatabaseValue] = []

        if !named.isEmpty {
            terms.append("UPPER(\(methodColumn)) IN (\(placeholders(named.count)))")
            arguments += named.map { $0.rawValue.databaseValue }
        }
        if methods.contains(.other) {
            let all = LogMethodFilter.namedMethods
            terms.append("UPPER(\(methodColumn)) NOT IN (\(placeholders(all.count)))")
            arguments += all.map { $0.rawValue.databaseValue }
        }
        return Clause(sql: "(" + terms.joined(separator: " OR ") + ")", arguments: arguments)
    }

    // Each status class is a half open range, for example 200 <= code < 300.
    static func statusClause(_ classes: Set<LogStatusClass>) -> Clause? {
        guard !classes.isEmpty else { return nil }
        let ordered = LogStatusClass.allCases.filter { classes.contains($0) }
        let terms = ordered.map { _ in "(\(statusColumn) >= ? AND \(statusColumn) < ?)" }
        let arguments = ordered.flatMap { [$0.codes.lowerBound.databaseValue, $0.codes.upperBound.databaseValue] }
        return Clause(sql: "(" + terms.joined(separator: " OR ") + ")", arguments: arguments)
    }

    static func processNameClause(_ processName: String?) -> Clause? {
        guard let processName, !processName.isEmpty else { return nil }
        return Clause(sql: "\(processNameColumn) = ? COLLATE NOCASE", arguments: [processName.databaseValue])
    }

    private static func placeholders(_ count: Int) -> String {
        Array(repeating: "?", count: count).joined(separator: ", ")
    }
}
