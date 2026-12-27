//
//  LogExportFormatter.swift
//  SnifLeaf-macOS
//
//  Formats captured log entries as shell-safe cURL commands or JSON for Copy and Export.
//

import Foundation
import SnifLeafDomain

enum LogExportFormat: String, CaseIterable, Identifiable {
    case json
    case har
    case curl

    var id: String { rawValue }

    var title: String {
        switch self {
        case .json: return "JSON"
        case .har: return "HAR 1.2"
        case .curl: return "cURL commands"
        }
    }

    var fileExtension: String {
        switch self {
        case .json: return "json"
        case .har: return "har"
        case .curl: return "sh"
        }
    }
}

enum LogExportScope: String, CaseIterable, Identifiable {
    case selected
    case visible

    var id: String { rawValue }
}

enum LogExportFormatter {
    private static let skippedCurlHeaders: Set<String> = [
        "host",
        "content-length",
        "connection",
        "accept-encoding",
        "proxy-connection",
    ]

    /// Escapes a string using POSIX single quotes so it is safe to paste into bash or zsh.
    static func shellSingleQuote(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    /// Builds a cURL command for one captured request.
    static func curlCommand(for log: SnifLeafDomain.LogEntry) -> String {
        var lines: [String] = []
        lines.append("curl -X \(log.method.uppercased()) \(shellSingleQuote(log.url))")

        for header in parsedHeaders(from: log.requestHeaders) {
            let lower = header.name.lowercased()
            if lower.hasPrefix(":") || skippedCurlHeaders.contains(lower) {
                continue
            }
            lines.append("  -H \(shellSingleQuote("\(header.name): \(header.value)"))")
        }

        if let bodyData = log.requestBodyContent, !bodyData.isEmpty {
            if let text = String(data: bodyData, encoding: .utf8),
               !text.hasPrefix("[Content Truncated:") {
                lines.append("  --data-raw \(shellSingleQuote(text))")
            }
        }

        return lines.joined(separator: " \\\n")
    }

    /// Joins multiple requests into a runnable shell script of cURL commands.
    static func curlScript(for logs: [SnifLeafDomain.LogEntry]) -> String {
        var sections: [String] = ["#!/bin/sh"]
        for (index, log) in logs.enumerated() {
            sections.append("# Request \(index + 1): \(log.method.uppercased()) \(log.url)")
            sections.append(curlCommand(for: log))
        }
        return sections.joined(separator: "\n\n") + "\n"
    }

    /// Encodes captured entries as pretty-printed JSON with ISO 8601 timestamps.
    static func jsonString(for logs: [SnifLeafDomain.LogEntry]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(logs)
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    private static func parsedHeaders(from jsonString: String?) -> [(name: String, value: String)] {
        guard let jsonString,
              let data = jsonString.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        return dict.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.map { key in
            (name: key, value: "\(dict[key] ?? "")")
        }
    }
}
