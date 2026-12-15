//
//  ProxyConsoleLog.swift
//  SnifLeaf-macOS
//
//  The text side of the Proxy Control screen: which mitmdump output lines to show in
//  the Console Output card, how to color them, and the words for the status card.
//  Foundation only, so the unit tests can build it without the app.
//

import Foundation

/// One line in the Console Output card.
struct ProxyConsoleLine: Equatable, Identifiable {
    enum Kind: Equatable {
        case plain
        /// Good news, like the proxy starting to listen.
        case good
        /// Errors, failures and warnings.
        case warning
    }

    let id: Int
    let time: Date
    let text: String
    let kind: Kind
}

/// The newest mitmdump output lines. Older lines are dropped once the limit is reached,
/// so a long session does not grow without end.
struct ProxyConsoleLog: Equatable {
    static let defaultLimit = 200

    let limit: Int
    private(set) var lines: [ProxyConsoleLine] = []
    private var nextID = 0

    init(limit: Int = ProxyConsoleLog.defaultLimit) {
        self.limit = max(1, limit)
    }

    /// Adds one line of mitmdump output. Returns false when the line is not shown,
    /// for example the captured requests, which mitmdump prints as JSON.
    @discardableResult
    mutating func append(output raw: String, at time: Date = Date()) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isReadable(text) else { return false }
        add(text, kind: Self.kind(of: text), at: time)
        return true
    }

    /// Adds a line written by SnifLeaf itself, like "Proxy stopped."
    mutating func appendNotice(_ text: String, kind: ProxyConsoleLine.Kind, at time: Date = Date()) {
        add(text, kind: kind, at: time)
    }

    private mutating func add(_ text: String, kind: ProxyConsoleLine.Kind, at time: Date) {
        lines.append(ProxyConsoleLine(id: nextID, time: time, text: text, kind: kind))
        nextID += 1
        if lines.count > limit {
            lines.removeFirst(lines.count - limit)
        }
    }

    /// "Idle" is the placeholder the process manager starts with, and lines that start
    /// with a brace are captured requests, which belong on the Live Logs screen.
    static func isReadable(_ text: String) -> Bool {
        !text.isEmpty && text != "Idle" && !text.hasPrefix("{")
    }

    static func kind(of text: String) -> ProxyConsoleLine.Kind {
        let lower = text.lowercased()
        let warningWords = ["error", "failed", "warn", "exception", "traceback", "refused"]
        if warningWords.contains(where: lower.contains) { return .warning }
        let goodWords = ["listening", "loading script", "proxy started"]
        if goodWords.contains(where: lower.contains) { return .good }
        return .plain
    }

    /// The time column, like 18:31:02.
    static func timeText(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }
}

/// The words on the status card for a running or stopped proxy.
struct ProxyStatusText: Equatable {
    let title: String
    let message: String
    let status: String
    let buttonTitle: String

    init(isRunning: Bool, address: String) {
        if isRunning {
            title = "Proxy is running"
            message = "Capturing HTTP and HTTPS traffic sent to \(address)."
            status = "Active"
            buttonTitle = "Stop Proxy"
        } else {
            title = "Proxy is stopped"
            message = "Start the proxy to begin capturing network traffic."
            status = "Inactive"
            buttonTitle = "Start Proxy"
        }
    }
}
