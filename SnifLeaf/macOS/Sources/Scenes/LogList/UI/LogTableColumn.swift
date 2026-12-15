//
//  LogTableColumn.swift
//  SnifLeaf-macOS
//
//  The columns of the Live Logs table. The header and every row are built from
//  the same list of columns, so a column is described in one place only.
//  Sorting and column settings (resize, reorder, show and hide) can later be
//  added here without changing how the header and rows are drawn.
//

import SwiftUI
import SnifLeafDomain

enum LogColumnID: String, CaseIterable, Identifiable {
    case time
    case method
    case status
    case host
    case path
    case latency
    case requestSize
    case responseSize

    var id: String { rawValue }
}

struct LogColumn: Identifiable, Equatable {
    let id: LogColumnID
    let title: String
    /// Fixed width in points. nil means the column takes the space that is left.
    let width: CGFloat?
    /// The smallest width the column should get. Used to decide when the table is too narrow.
    let minWidth: CGFloat
    let alignment: Alignment

    var isFlexible: Bool { width == nil }

    /// The columns in their default order and widths.
    static let all: [LogColumn] = [
        LogColumn(id: .time, title: "Time", width: 86, minWidth: 78, alignment: .leading),
        LogColumn(id: .method, title: "Method", width: 52, minWidth: 46, alignment: .leading),
        LogColumn(id: .status, title: "Status", width: 48, minWidth: 44, alignment: .leading),
        LogColumn(id: .host, title: "Host", width: 158, minWidth: 70, alignment: .leading),
        LogColumn(id: .path, title: "Path", width: nil, minWidth: 150, alignment: .leading),
        LogColumn(id: .latency, title: "Latency", width: 90, minWidth: 74, alignment: .trailing),
        LogColumn(id: .requestSize, title: "Request", width: 62, minWidth: 50, alignment: .trailing),
        LogColumn(id: .responseSize, title: "Response", width: 70, minWidth: 56, alignment: .trailing),
    ]

    /// The columns that fit in the given width. When the table is too narrow,
    /// the Request size column is hidden first. The size is still shown in the inspector.
    static func visible(in tableWidth: CGFloat) -> [LogColumn] {
        guard tableWidth > 0, tableWidth < neededWidth(for: all) else { return all }
        return all.filter { $0.id != .requestSize }
    }

    private static func neededWidth(for columns: [LogColumn]) -> CGFloat {
        let columnsWidth = columns.reduce(0) { $0 + ($1.width ?? $1.minWidth) }
        let gaps = LogTableMetrics.columnSpacing * CGFloat(max(columns.count - 1, 0))
        return columnsWidth + gaps + LogTableMetrics.horizontalPadding * 2
    }
}

/// Sizes shared by the header and the rows, so their columns line up.
enum LogTableMetrics {
    static let rowHeight: CGFloat = 26
    static let headerHeight: CGFloat = 28
    static let columnSpacing: CGFloat = 12
    static let horizontalPadding: CGFloat = 16
}

/// Text formats used by the table cells.
enum LogTableFormat {
    // Formatters are slow to create, so one is kept and reused. Only used on the main thread.
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    /// "14:03:27" and ".123", so the milliseconds can be drawn lighter.
    static func time(_ date: Date) -> (clock: String, milliseconds: String) {
        let ms = Int((date.timeIntervalSince1970 * 1000).rounded(.down)) % 1000
        return (timeFormatter.string(from: date), String(format: ".%03d", ms))
    }

    /// Latency in seconds shown as "87 ms" or "1.25 s".
    static func latency(_ seconds: Double) -> String {
        let ms = seconds * 1000
        if ms >= 1000 { return String(format: "%.2f s", ms / 1000) }
        return "\(Int(ms.rounded())) ms"
    }

    /// Byte counts shown as "512 B", "1.2 KB", "34 KB" or "1.5 MB".
    static func bytes(_ count: Int) -> String {
        let value = Double(count)
        if count < 1000 { return "\(count) B" }
        if count < 1_000_000 {
            return String(format: count < 10_000 ? "%.1f KB" : "%.0f KB", value / 1000)
        }
        return String(format: "%.1f MB", value / 1_000_000)
    }

    /// The path, and the query part of the URL (from "?"), which is drawn in a lighter color.
    static func pathAndQuery(for log: SnifLeafDomain.LogEntry) -> (path: String, query: String) {
        let query: String
        if let mark = log.url.firstIndex(of: "?") {
            query = String(log.url[mark...])
        } else {
            query = ""
        }
        if let path = log.path, !path.isEmpty {
            return (path, query)
        }
        // Without a stored path, show the URL without its query.
        let urlWithoutQuery = query.isEmpty ? log.url : String(log.url.dropLast(query.count))
        return (urlWithoutQuery, query)
    }

    enum LatencyClass {
        case normal, slow, verySlow
    }

    /// Same limits as the design: 400 ms and more is slow, 1 s and more is very slow.
    static func latencyClass(_ seconds: Double) -> LatencyClass {
        if seconds >= 1 { return .verySlow }
        if seconds >= 0.4 { return .slow }
        return .normal
    }

    /// How full the small latency bar is, from 0.06 to 1, on a log scale up to 3 s.
    static func latencyBarFraction(_ seconds: Double) -> CGFloat {
        let ms = max(seconds * 1000, 1)
        let fraction = log10(ms) / log10(3000)
        return CGFloat(min(1, max(0.06, fraction)))
    }
}

extension Theme {
    func methodColor(_ method: String) -> Color {
        switch method.uppercased() {
        case "GET": return mGet
        case "POST": return mPost
        case "PUT": return mPut
        case "PATCH": return mPatch
        case "DELETE": return mDelete
        default: return mOther
        }
    }

    func statusColor(_ code: Int) -> Color {
        switch code {
        case 200..<300: return ok
        case 300..<400: return warn
        case 400..<500: return danger
        case 500..<600: return server
        default: return text3
        }
    }
}
