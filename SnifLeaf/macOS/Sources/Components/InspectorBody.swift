//
//  InspectorBody.swift
//  SnifLeaf-macOS
//
//  Turns a captured request or response body into what the inspector shows:
//  nothing, a binary note, plain text, or JSON with a pretty printed form.
//  Plain Foundation code, so all of it can be tested without views.
//

import Foundation

// MARK: - Pretty printer

/// Re-indents JSON text with two spaces.
///
/// It walks the text once and only moves white space around, so keys keep their order
/// and numbers keep their exact spelling (JSONSerialization would sort keys and could
/// turn 1.0 into 1). It is used only after the text was checked to be valid JSON.
enum JSONPrettyPrinter {

    /// The pretty text when the body is a JSON object or array, otherwise nil.
    /// Strings, numbers and other single values are left alone, like in the design.
    static func prettyPrinted(_ text: String) -> String? {
        guard isJSONContainer(text) else { return nil }
        return reindent(text)
    }

    /// Whether the text is a valid JSON object or array.
    static func isJSONContainer(_ text: String) -> Bool {
        guard let first = text.first(where: { !$0.isWhitespace }), first == "{" || first == "[",
              let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else { return false }
        return object is [Any] || object is [String: Any]
    }

    static func reindent(_ text: String, indentWidth: Int = 2) -> String {
        let input = Array(text.utf8)
        var output: [UInt8] = []
        output.reserveCapacity(input.count + input.count / 4)

        var depth = 0
        var inString = false
        var escaped = false
        var index = 0

        func newline() {
            output.append(UInt8(ascii: "\n"))
            output.append(contentsOf: repeatElement(UInt8(ascii: " "), count: depth * indentWidth))
        }

        // The next character after index that is not white space.
        func nextSignificant(after position: Int) -> UInt8? {
            var next = position + 1
            while next < input.count {
                if !isWhitespace(input[next]) { return input[next] }
                next += 1
            }
            return nil
        }

        while index < input.count {
            let byte = input[index]

            if inString {
                output.append(byte)
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                index += 1
                continue
            }

            switch byte {
            case UInt8(ascii: "\""):
                inString = true
                output.append(byte)
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                let close = byte == UInt8(ascii: "{") ? UInt8(ascii: "}") : UInt8(ascii: "]")
                output.append(byte)
                if nextSignificant(after: index) == close {
                    // An empty object or array stays on one line: {} or [].
                    output.append(close)
                    while input[index] != close { index += 1 }
                } else {
                    depth += 1
                    newline()
                }
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                depth = max(depth - 1, 0)
                newline()
                output.append(byte)
            case UInt8(ascii: ","):
                output.append(byte)
                newline()
            case UInt8(ascii: ":"):
                output.append(contentsOf: [UInt8(ascii: ":"), UInt8(ascii: " ")])
            default:
                if !isWhitespace(byte) { output.append(byte) }
            }
            index += 1
        }
        return String(decoding: output, as: UTF8.self)
    }

    private static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09
    }
}

// MARK: - Syntax colors

/// Splits one line of pretty printed JSON into colored parts.
enum JSONSyntax {
    enum Kind: Equatable {
        case key
        case string
        case number
        case literal      // true, false, null
        case punctuation  // { } [ ] , :
        case plain        // white space and anything else
    }

    struct Token: Equatable {
        let kind: Kind
        let text: String
    }

    /// The parts of one line, in order. Joining their text gives the line back.
    /// A JSON string never holds a raw line break, so every string starts and ends on the same line.
    static func tokens(in line: String) -> [Token] {
        var tokens: [Token] = []
        let characters = Array(line)
        var index = 0

        func append(_ kind: Kind, _ text: String) {
            // Neighbors of the same kind are merged, so a line has few parts.
            if let last = tokens.last, last.kind == kind {
                tokens[tokens.count - 1] = Token(kind: kind, text: last.text + text)
            } else {
                tokens.append(Token(kind: kind, text: text))
            }
        }

        while index < characters.count {
            let character = characters[index]
            if character == "\"" {
                var end = index + 1
                var escaped = false
                while end < characters.count {
                    if escaped { escaped = false } else if characters[end] == "\\" { escaped = true } else if characters[end] == "\"" { break }
                    end += 1
                }
                end = min(end, characters.count - 1)
                let text = String(characters[index...end])
                // A string followed by a colon is a key.
                var after = end + 1
                while after < characters.count, characters[after] == " " { after += 1 }
                let isKey = after < characters.count && characters[after] == ":"
                append(isKey ? .key : .string, text)
                index = end + 1
            } else if "{}[],:".contains(character) {
                append(.punctuation, String(character))
                index += 1
            } else if character == "-" || character.isNumber {
                var end = index
                while end < characters.count, "0123456789+-.eE".contains(characters[end]) { end += 1 }
                append(.number, String(characters[index..<end]))
                index = end
            } else if let literal = ["true", "false", "null"].first(where: { matches($0, characters, at: index) }) {
                append(.literal, literal)
                index += literal.count
            } else {
                append(.plain, String(character))
                index += 1
            }
        }
        return tokens
    }

    private static func matches(_ word: String, _ characters: [Character], at index: Int) -> Bool {
        let end = index + word.count
        guard end <= characters.count else { return false }
        return String(characters[index..<end]) == word
    }
}

// MARK: - Body preview

/// What the inspector shows for one body.
struct BodyPreview: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// No body was captured, or it has zero bytes.
        case empty
        /// Images, archives and anything that is not text. Only the size is shown.
        case binary
        /// Text that is not a JSON object or array.
        case text
        /// A JSON object or array. Has a pretty form as well as the raw text.
        case json
    }

    let kind: Kind
    /// The Content-Type header, if there was one.
    let contentType: String?
    /// The size of the whole body.
    let byteCount: Int
    /// The text as captured, cut to the display limits.
    let raw: String
    /// The pretty printed JSON, cut to the display limits. Nil when the body is not JSON.
    let pretty: String?
    /// True when raw or pretty was cut. The Copy button still copies the whole body.
    let isTruncated: Bool
    /// Parsed form key/value fields when Content-Type is application/x-www-form-urlencoded.
    let formFields: [FormBodyField]
    /// Short structure summary for JSON bodies, e.g. "4 keys" or "12 items".
    let jsonSummary: String?

    /// Very long bodies make the inspector slow, so only this much is drawn.
    static let maxDisplayCharacters = 60_000
    static let maxDisplayLines = 1_500
    /// Bodies larger than this are not checked for JSON. They are shown as plain text.
    static let maxJSONBytes = 5_000_000

    var hasPrettyForm: Bool { pretty != nil }
    var isImage: Bool {
        guard kind == .binary, let type = mediaType?.lowercased() else { return false }
        return type.hasPrefix("image/")
    }
    var hasFormFields: Bool { !formFields.isEmpty }

    /// The content type without parameters, for example "application/json" for
    /// "application/json; charset=utf-8". Nil when there is no content type.
    var mediaType: String? {
        guard let contentType else { return nil }
        let type = contentType.split(separator: ";", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return type.isEmpty ? nil : type
    }

    /// The text for a display mode. Raw is used when there is no pretty form.
    func text(pretty usePretty: Bool) -> String {
        usePretty ? (pretty ?? raw) : raw
    }

    static func make(data: Data?, contentType: String?) -> BodyPreview {
        guard let data, !data.isEmpty else {
            return BodyPreview(kind: .empty, contentType: contentType, byteCount: 0, raw: "", pretty: nil, isTruncated: false, formFields: [], jsonSummary: nil)
        }
        guard !isBinary(data, contentType: contentType), let text = String(data: data, encoding: .utf8) else {
            return BodyPreview(kind: .binary, contentType: contentType, byteCount: data.count, raw: "", pretty: nil, isTruncated: false, formFields: [], jsonSummary: nil)
        }

        let pretty = data.count <= maxJSONBytes ? JSONPrettyPrinter.prettyPrinted(text) : nil
        let jsonSummary = pretty != nil ? Self.summarizeJSON(data: data) : nil
        let formFields = Self.parseFormFields(text: text, contentType: contentType)
        let (shownRaw, rawCut) = limited(text)
        let shownPretty = pretty.map(limited)
        return BodyPreview(
            kind: pretty == nil ? .text : .json,
            contentType: contentType,
            byteCount: data.count,
            raw: shownRaw,
            pretty: shownPretty?.0,
            isTruncated: rawCut || (shownPretty?.1 ?? false),
            formFields: formFields,
            jsonSummary: jsonSummary
        )
    }

    /// The whole body as text, for the Copy button. Nil for binary or empty bodies.
    static func fullText(of data: Data?) -> String? {
        guard let data, !data.isEmpty else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Private

    // Content types that are never shown as text, even when the bytes happen to be valid UTF-8.
    private static let binaryTypePrefixes = [
        "image/", "audio/", "video/", "font/",
        "application/octet-stream", "application/zip", "application/gzip", "application/pdf",
        "application/x-protobuf", "application/protobuf", "application/grpc", "application/wasm",
    ]

    // SVG is an image type, but it is plain XML text.
    private static let textTypeExceptions = ["image/svg+xml"]

    static func isBinary(_ data: Data, contentType: String?) -> Bool {
        if let type = contentType?.lowercased() {
            if textTypeExceptions.contains(where: type.hasPrefix) { return false }
            if binaryTypePrefixes.contains(where: type.hasPrefix) { return true }
        }
        // A zero byte near the start means the body is not text, whatever the header says.
        return data.prefix(1024).contains(0)
    }

    // Cuts text to the display limits: whichever of the line or character limit comes first.
    private static func limited(_ text: String) -> (String, Bool) {
        var lines = 0
        var count = 0
        for index in text.indices {
            count += 1
            if text[index] == "\n" { lines += 1 }
            if lines >= maxDisplayLines || count >= maxDisplayCharacters {
                let end = text.index(after: index)
                return end == text.endIndex ? (text, false) : (String(text[..<index]), true)
            }
        }
        return (text, false)
    }
}


// MARK: Form fields, JSON summary, and Download filename helpers

struct FormBodyField: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let value: String
}

extension BodyPreview {
    static func parseFormFields(text: String, contentType: String?) -> [FormBodyField] {
        guard let ct = contentType?.lowercased(), ct.contains("application/x-www-form-urlencoded") else {
            return []
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let pairs = trimmed.split(separator: "&", omittingEmptySubsequences: true)
        return pairs.enumerated().map { index, pair in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let rawName = String(parts[0]).replacingOccurrences(of: "+", with: " ")
            let rawValue = parts.count > 1 ? String(parts[1]).replacingOccurrences(of: "+", with: " ") : ""
            let name = rawName.removingPercentEncoding ?? rawName
            let value = rawValue.removingPercentEncoding ?? rawValue
            return FormBodyField(id: index, name: name, value: value)
        }
    }

    static func summarizeJSON(data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        if let dict = obj as? [String: Any] {
            return dict.count == 1 ? "1 key" : "\(dict.count) keys"
        }
        if let array = obj as? [Any] {
            return array.count == 1 ? "1 item" : "\(array.count) items"
        }
        return nil
    }
}

enum BodyDownloadHelper {
    static func suggestedFileName(urlString: String, contentType: String?, isRequest: Bool) -> String {
        let baseName: String
        if let url = URL(string: urlString),
           !url.lastPathComponent.isEmpty,
           url.lastPathComponent != "/" {
            let cleaned = url.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
            baseName = cleaned.isEmpty ? (isRequest ? "request-body" : "response-body") : cleaned
        } else {
            baseName = isRequest ? "request-body" : "response-body"
        }

        let ext = fileExtension(for: contentType)
        return "\(baseName)-\(isRequest ? "request" : "response").\(ext)"
    }

    static func fileExtension(for contentType: String?) -> String {
        let media = contentType?
            .split(separator: ";", maxSplits: 1)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""

        switch media {
        case "application/json", "text/json": return "json"
        case "text/html": return "html"
        case "text/css": return "css"
        case "text/javascript", "application/javascript": return "js"
        case "application/xml", "text/xml": return "xml"
        case "application/x-www-form-urlencoded": return "txt"
        case "image/png": return "png"
        case "image/jpeg": return "jpg"
        case "image/gif": return "gif"
        case "image/webp": return "webp"
        case "image/svg+xml": return "svg"
        case "application/pdf": return "pdf"
        case "text/plain": return "txt"
        default: return media.hasPrefix("text/") ? "txt" : "bin"
        }
    }
}
