//
//  InspectorFormatting.swift
//  SnifLeaf-macOS
//
//  Small text helpers for the inspector: header lists, status text and URL parts.
//  Plain Foundation code with no views, so it can be tested on its own.
//

import Foundation

/// One header or query parameter, as shown in the inspector tables.
struct InspectorField: Equatable, Identifiable {
    let name: String
    let value: String

    // Names can repeat in a query string, so the position is part of the id.
    let position: Int
    var id: Int { position }
}

enum InspectorFormatting {

    /// Reads headers or query parameters stored as a JSON object string, for example
    /// {"Host": "example.com", "Accept": "*/*"}.
    ///
    /// The fields keep the order they have in the stored text, which is the order the
    /// request sent them in. JSONSerialization alone would lose that order.
    /// Values that are not strings (numbers, lists) are shown as their JSON text.
    /// Missing, empty or broken text gives an empty list.
    static func fields(fromJSON text: String?) -> [InspectorField] {
        guard let text, let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              !object.isEmpty else { return [] }

        // Where each key first appears as a key (quoted and followed by a colon),
        // used to put the keys back in order.
        func position(of key: String) -> String.Index {
            let pattern = NSRegularExpression.escapedPattern(for: encodedKey(key)) + "\\s*:"
            return text.range(of: pattern, options: .regularExpression)?.lowerBound ?? text.endIndex
        }

        let ordered = object.keys.sorted { lhs, rhs in
            let left = position(of: lhs), right = position(of: rhs)
            return left == right ? lhs < rhs : left < right
        }
        return ordered.enumerated().map { index, key in
            InspectorField(name: key, value: displayValue(object[key]), position: index)
        }
    }

    /// The value of a header, found without case, since header names are not case sensitive.
    static func value(of name: String, in fields: [InspectorField]) -> String? {
        fields.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// The usual reason phrase for a status code, or an empty string for unknown codes.
    static func statusText(for code: Int) -> String {
        if let text = knownStatusText[code] { return text }
        switch code {
        case 100..<200: return "Informational"
        case 200..<300: return "Success"
        case 300..<400: return "Redirect"
        case 400..<500: return "Client Error"
        case 500..<600: return "Server Error"
        default: return ""
        }
    }

    /// A URL split for the inspector header: the scheme and the query are shown dimmer
    /// than the host and path. A URL without a scheme keeps everything in "main".
    struct URLParts: Equatable {
        var scheme: String
        var main: String
        var query: String
    }

    static func urlParts(_ url: String) -> URLParts {
        var rest = Substring(url)
        var scheme = ""
        if let range = rest.range(of: "://") {
            scheme = String(rest[..<range.upperBound])
            rest = rest[range.upperBound...]
        }
        if let questionMark = rest.firstIndex(of: "?") {
            return URLParts(scheme: scheme, main: String(rest[..<questionMark]), query: String(rest[questionMark...]))
        }
        return URLParts(scheme: scheme, main: String(rest), query: "")
    }

    // MARK: - Private

    private static let knownStatusText: [Int: String] = [
        100: "Continue", 101: "Switching Protocols",
        200: "OK", 201: "Created", 202: "Accepted", 204: "No Content", 206: "Partial Content",
        301: "Moved Permanently", 302: "Found", 303: "See Other", 304: "Not Modified",
        307: "Temporary Redirect", 308: "Permanent Redirect",
        400: "Bad Request", 401: "Unauthorized", 402: "Payment Required", 403: "Forbidden",
        404: "Not Found", 405: "Method Not Allowed", 408: "Request Timeout", 409: "Conflict",
        410: "Gone", 413: "Payload Too Large", 415: "Unsupported Media Type", 422: "Unprocessable Content",
        429: "Too Many Requests",
        500: "Internal Server Error", 501: "Not Implemented", 502: "Bad Gateway",
        503: "Service Unavailable", 504: "Gateway Timeout",
    ]

    // The key as it appears in JSON text, with quotes and escapes, so "a\"b" is found too.
    private static func encodedKey(_ key: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [key], options: [.withoutEscapingSlashes]),
              let array = String(data: data, encoding: .utf8) else { return "\"\(key)\"" }
        // The array looks like ["key"]. Drop the brackets.
        return String(array.dropFirst().dropLast())
    }

    private static func displayValue(_ value: Any?) -> String {
        switch value {
        case let string as String:
            return string
        case nil, is NSNull:
            return ""
        case let number as NSNumber:
            // JSON true and false also arrive as NSNumber.
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
            return number.stringValue
        default:
            if let value, JSONSerialization.isValidJSONObject(value),
               let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]),
               let text = String(data: data, encoding: .utf8) {
                return text
            }
            return String(describing: value!)
        }
    }
}
