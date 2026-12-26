//
//  LogTableColumn.swift
//  SnifLeaf-macOS
//
//  The columns of the Live Logs table. The header and every row are built from
//  the same list of columns, so a column is described in one place only.
//  Each column also says how it sorts and how far it can be resized.
//  The user's order, widths and hidden columns come from LogColumnLayout;
//  resolved(layout:tableWidth:) turns that layout into the columns to draw.
//

import SwiftUI
import SnifLeafDomain

enum LogColumnID: String, CaseIterable, Identifiable {
    case time
    case method
    case status
    case app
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
    /// Width in points to draw the column at. nil means the column takes the space that is left.
    /// In LogColumn.all this is the default width.
    let width: CGFloat?
    /// The smallest width the column can get. For the flexible column it is used
    /// to decide when the table is too narrow.
    let minWidth: CGFloat
    /// The largest width a drag can give the column. Not used by the flexible column.
    let maxWidth: CGFloat
    let alignment: Alignment
    /// The database sort for this column. nil means the column cannot be sorted.
    let sortKey: LogSortKey?
    /// A required column cannot be hidden from the header menu.
    let isRequired: Bool

    var isFlexible: Bool { width == nil }

    /// The columns in their default order and widths. Path is required: it is the only
    /// flexible column, so the rows always fill the width.
    static let all: [LogColumn] = [
        LogColumn(id: .time, title: "Time", width: 86, minWidth: 78, maxWidth: 180, alignment: .leading, sortKey: .time, isRequired: false),
        LogColumn(id: .method, title: "Method", width: 52, minWidth: 46, maxWidth: 110, alignment: .leading, sortKey: .method, isRequired: false),
        LogColumn(id: .status, title: "Status", width: 48, minWidth: 44, maxWidth: 100, alignment: .leading, sortKey: .status, isRequired: false),
        LogColumn(id: .app, title: "App", width: 104, minWidth: 68, maxWidth: 220, alignment: .leading, sortKey: .processName, isRequired: false),
        LogColumn(id: .host, title: "Host", width: 158, minWidth: 70, maxWidth: 420, alignment: .leading, sortKey: .host, isRequired: false),
        LogColumn(id: .path, title: "Path", width: nil, minWidth: 150, maxWidth: .infinity, alignment: .leading, sortKey: .path, isRequired: true),
        LogColumn(id: .latency, title: "Latency", width: 90, minWidth: 74, maxWidth: 200, alignment: .trailing, sortKey: .latency, isRequired: false),
        LogColumn(id: .requestSize, title: "Request", width: 62, minWidth: 50, maxWidth: 160, alignment: .trailing, sortKey: .requestSize, isRequired: false),
        LogColumn(id: .responseSize, title: "Response", width: 70, minWidth: 56, maxWidth: 160, alignment: .trailing, sortKey: .responseSize, isRequired: false),
    ]

    /// The layout rules for every column, in the default order.
    static let specs: [ColumnSpec] = all.map { column in
        ColumnSpec(
            id: column.id.rawValue,
            defaultWidth: column.width.map(Double.init),
            minWidth: Double(column.minWidth),
            maxWidth: Double(column.maxWidth),
            isRequired: column.isRequired
        )
    }

    /// The column that sorts by this key, if any.
    static func column(for sortKey: LogSortKey) -> LogColumn? {
        all.first { $0.sortKey == sortKey }
    }

    /// The columns to draw: shown columns of the layout, in its order and widths.
    /// When the table is too narrow, the Request size column is left out first,
    /// as before. The size is still shown in the inspector, and the layout itself
    /// is not changed, so the column comes back when there is room again.
    static func resolved(layout: LogColumnLayout, tableWidth: CGFloat) -> [LogColumn] {
        let columns: [LogColumn] = layout.visibleIDs.compactMap { rawID in
            guard let id = LogColumnID(rawValue: rawID),
                  let base = all.first(where: { $0.id == id }) else { return nil }
            let width = layout.width(of: rawID, in: specs).map { CGFloat($0) }
            return base.withWidth(width)
        }
        guard tableWidth > 0, tableWidth < neededWidth(for: columns) else { return columns }
        return columns.filter { $0.id != .requestSize || $0.isRequired }
    }

    func withWidth(_ newWidth: CGFloat?) -> LogColumn {
        LogColumn(
            id: id,
            title: title,
            width: isFlexible ? nil : newWidth,
            minWidth: minWidth,
            maxWidth: maxWidth,
            alignment: alignment,
            sortKey: sortKey,
            isRequired: isRequired
        )
    }

    private static func neededWidth(for columns: [LogColumn]) -> CGFloat {
        let columnsWidth = columns.reduce(0) { $0 + ($1.width ?? $1.minWidth) }
        let gaps = LogTableMetrics.columnSpacing * CGFloat(max(columns.count - 1, 0))
        return columnsWidth + gaps + LogTableMetrics.horizontalPadding * 2
    }
}

extension LogSortKey {
    /// The direction used the first time a column is clicked.
    /// Text columns start from A, the others start from the largest or newest value.
    var ascendingFirst: Bool {
        switch self {
        case .method, .processName, .host, .path: return true
        case .time, .status, .latency, .requestSize, .responseSize: return false
        }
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

    /// Builds text with the first case-insensitive match of `term` given a highlight background.
    /// A plain range search, run only when a row is drawn. An empty term returns the text as is.
    static func highlighted(_ text: String, term: String, color: Color, highlight: Color) -> AttributedString {
        var result = AttributedString()
        guard !term.isEmpty,
              let match = text.range(of: term, options: .caseInsensitive) else {
            var plain = AttributedString(text)
            plain.foregroundColor = color
            return plain
        }
        var before = AttributedString(String(text[..<match.lowerBound]))
        var found = AttributedString(String(text[match]))
        var after = AttributedString(String(text[match.upperBound...]))
        before.foregroundColor = color
        found.foregroundColor = color
        found.backgroundColor = highlight
        after.foregroundColor = color
        result.append(before)
        result.append(found)
        result.append(after)
        return result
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
