//
//  LogTableViews.swift
//  SnifLeaf-macOS
//
//  The header and the rows of the Live Logs table.
//  Both are drawn from the same [LogColumn] list, so the columns always line up.
//

import SwiftUI
import SnifLeafDomain

/// The row of column titles above the table. It sits outside the scroll view, so it stays in place.
struct LogTableHeaderView: View {
    let columns: [LogColumn]
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: LogTableMetrics.columnSpacing) {
            ForEach(columns) { column in
                Text(column.title)
                    .lineLimit(1)
                    .logColumnFrame(column)
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(theme.text3)
        .padding(.horizontal, LogTableMetrics.horizontalPadding)
        .frame(height: LogTableMetrics.headerHeight)
        .frame(maxWidth: .infinity)
        .background(theme.bgWindow)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.line)
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One captured request as a table row.
struct LogTableRowView: View {
    let log: SnifLeafDomain.LogEntry
    let columns: [LogColumn]
    let isSelected: Bool
    /// Every second row gets a slightly different background, to help the eye follow a row.
    let isAlternate: Bool

    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: LogTableMetrics.columnSpacing) {
            ForEach(columns) { column in
                cell(for: column)
                    .logColumnFrame(column)
            }
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .padding(.horizontal, LogTableMetrics.horizontalPadding)
        .frame(height: LogTableMetrics.rowHeight)
        .frame(maxWidth: .infinity)
        .background(rowBackground)
        .overlay(alignment: .leading) {
            // A thin accent line on the left edge of the selected row.
            if isSelected {
                Rectangle()
                    .fill(theme.accent)
                    .frame(width: 2)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.hair)
                .frame(height: 1)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var rowBackground: Color {
        if isSelected { return theme.bgSelected }
        if isHovered { return theme.bgHover }
        return isAlternate ? theme.bgRowAlt : .clear
    }

    @ViewBuilder
    private func cell(for column: LogColumn) -> some View {
        switch column.id {
        case .time:
            let time = LogTableFormat.time(log.timestamp)
            Text("\(Text(time.clock))\(Text(time.milliseconds).foregroundStyle(theme.text3.opacity(0.6)))")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(theme.text3)

        case .method:
            Text(log.method.uppercased())
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.methodColor(log.method))

        case .status:
            HStack(spacing: 6) {
                Circle()
                    .frame(width: 6, height: 6)
                Text(String(log.statusCode))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            }
            .foregroundStyle(theme.statusColor(log.statusCode))

        case .host:
            Text(log.host ?? "")
                .foregroundStyle(theme.text2)
                .truncationMode(.tail)
                .help(log.host ?? "")

        case .path:
            let parts = LogTableFormat.pathAndQuery(for: log)
            // Requests that failed (status 400 and up) show their path in the error color.
            let pathColor = log.statusCode >= 400 ? theme.errorText : theme.text1
            Text("\(Text(parts.path).foregroundStyle(pathColor))\(Text(parts.query).foregroundStyle(theme.text3))")
                .font(.system(size: 12, design: .monospaced))
                .truncationMode(.tail)
                .help(log.url)

        case .latency:
            LatencyCell(seconds: log.latency)

        case .requestSize:
            sizeText(log.requestSize)

        case .responseSize:
            sizeText(log.responseSize)
        }
    }

    private func sizeText(_ bytes: Int) -> some View {
        Text(LogTableFormat.bytes(bytes))
            .font(.system(size: 11.5, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(theme.text3)
    }
}

/// Latency in ms with a small bar. Slow and very slow requests change color.
private struct LatencyCell: View {
    let seconds: Double
    @Environment(\.theme) private var theme

    var body: some View {
        let latencyClass = LogTableFormat.latencyClass(seconds)
        HStack(spacing: 8) {
            Text(LogTableFormat.latency(seconds))
                .font(.system(size: 11.5, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(textColor(latencyClass))
            Capsule()
                .fill(theme.track)
                .frame(width: 26, height: 3)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(barColor(latencyClass))
                        .frame(width: 26 * LogTableFormat.latencyBarFraction(seconds), height: 3)
                }
        }
    }

    private func textColor(_ latencyClass: LogTableFormat.LatencyClass) -> Color {
        switch latencyClass {
        case .normal: return theme.text2
        case .slow: return theme.latSlowText
        case .verySlow: return theme.latVerySlowText
        }
    }

    private func barColor(_ latencyClass: LogTableFormat.LatencyClass) -> Color {
        switch latencyClass {
        case .normal: return theme.latOk
        case .slow: return theme.latSlow
        case .verySlow: return theme.latVerySlow
        }
    }
}

private extension View {
    /// Gives a header title or a cell the width and alignment of its column.
    @ViewBuilder
    func logColumnFrame(_ column: LogColumn) -> some View {
        if let width = column.width {
            frame(width: width, alignment: column.alignment)
        } else {
            frame(minWidth: 0, maxWidth: .infinity, alignment: column.alignment)
        }
    }
}
