//
//  LogTableViews.swift
//  SnifLeaf-macOS
//
//  The header and the rows of the Live Logs table.
//  Both are drawn from the same [LogColumn] list, so the columns always line up.
//  The header also lets the user resize, move, show and hide columns.
//

import SwiftUI
import SnifLeafDomain

/// The row of column titles above the table. It sits outside the scroll view, so it stays in place.
/// - Click a sortable title to sort by it. Click it again to flip the direction.
/// - Drag a title to move the column. A thin accent line shows where it will go.
/// - Drag the edge of a title that faces Path to resize the column. Double-click the edge to reset it.
/// - Right-click for a menu that shows or hides columns and resets the layout.
struct LogTableHeaderView: View {
    /// The columns being drawn, in order, with their current widths.
    let columns: [LogColumn]
    let sortOrder: LogSortOrder
    let onSort: (LogSortKey) -> Void
    @ObservedObject var layoutStore: LogColumnLayoutStore

    @Environment(\.theme) private var theme
    /// Where each title sits in the header, used to find the drop place while moving a column.
    @State private var cellFrames: [LogColumnID: CGRect] = [:]
    @State private var drag: ColumnDrag?

    fileprivate static let coordinateSpace = "LogTableHeader"

    var body: some View {
        HStack(spacing: LogTableMetrics.columnSpacing) {
            ForEach(Array(columns.enumerated()), id: \.element.id) { index, column in
                HeaderCell(
                    column: column,
                    position: index + 1,
                    columnCount: columns.count,
                    resizeEdge: resizeEdge(for: column),
                    sortOrder: sortOrder,
                    isLifted: drag?.column == column.id,
                    dropEdge: drag?.target?.id == column.id ? drag?.target?.edge : nil,
                    layoutStore: layoutStore,
                    onSort: onSort,
                    onDragChanged: { location in dragChanged(column.id, to: location) },
                    onDragEnded: { dragEnded() }
                )
                .logColumnFrame(column)
                .onGeometryChange(for: CGRect.self) { geometry in
                    geometry.frame(in: .named(Self.coordinateSpace))
                } action: { frame in
                    cellFrames[column.id] = frame
                }
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(theme.text3)
        .padding(.horizontal, LogTableMetrics.horizontalPadding)
        .logTableLine(height: LogTableMetrics.headerHeight)
        .coordinateSpace(name: Self.coordinateSpace)
        .overlay(alignment: .topLeading) { dragGhost }
        .background(theme.bgWindow)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.line)
                .frame(height: 1)
        }
        .contentShape(Rectangle())
        .contextMenu {
            LogColumnsMenu(layoutStore: layoutStore)
        }
    }

    // The resize edge faces the flexible Path column, like in the design:
    // columns before Path resize from their right edge, columns after it from their left edge.
    private func resizeEdge(for column: LogColumn) -> HorizontalEdge? {
        guard !column.isFlexible, let index = columns.firstIndex(of: column) else { return nil }
        if let flexibleIndex = columns.firstIndex(where: { $0.isFlexible }), index > flexibleIndex {
            return .leading
        }
        return .trailing
    }

    private func dragChanged(_ id: LogColumnID, to location: CGPoint) {
        drag = ColumnDrag(column: id, location: location, target: dropTarget(at: location.x, moving: id))
    }

    private func dragEnded() {
        if let drag, let target = drag.target {
            layoutStore.move(drag.column, nextTo: target.id, after: target.edge == .trailing)
        }
        drag = nil
    }

    /// The column under the pointer and the side of it the moved column would go to.
    /// Each title counts half of the gap on both sides, so there is no dead space between titles.
    private func dropTarget(at x: CGFloat, moving id: LogColumnID) -> DropTarget? {
        let halfGap = LogTableMetrics.columnSpacing / 2
        for column in columns {
            guard let frame = cellFrames[column.id],
                  x >= frame.minX - halfGap, x < frame.maxX + halfGap else { continue }
            guard column.id != id else { return nil }
            return DropTarget(id: column.id, edge: x > frame.midX ? .trailing : .leading)
        }
        return nil
    }

    /// A small label with the column title that follows the pointer while moving a column.
    @ViewBuilder
    private var dragGhost: some View {
        if let drag, let column = columns.first(where: { $0.id == drag.column }) {
            Text(column.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.text1)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(theme.bgPop)
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                )
                .fixedSize()
                .position(x: drag.location.x + 40, y: LogTableMetrics.headerHeight / 2)
                .allowsHitTesting(false)
        }
    }
}

private struct ColumnDrag: Equatable {
    let column: LogColumnID
    let location: CGPoint
    let target: DropTarget?
}

private struct DropTarget: Equatable {
    let id: LogColumnID
    let edge: HorizontalEdge
}

/// One column title. It sorts on click, moves on drag, and has a resize edge
/// when the column has a fixed width.
private struct HeaderCell: View {
    let column: LogColumn
    let position: Int
    let columnCount: Int
    let resizeEdge: HorizontalEdge?
    let sortOrder: LogSortOrder
    /// True while this column is being moved. The title fades, like in the design.
    let isLifted: Bool
    /// The side where the moved column would be dropped, when it is this one.
    let dropEdge: HorizontalEdge?
    @ObservedObject var layoutStore: LogColumnLayoutStore
    let onSort: (LogSortKey) -> Void
    let onDragChanged: (CGPoint) -> Void
    let onDragEnded: () -> Void

    @Environment(\.theme) private var theme
    @State private var isHovered = false

    private var isSorted: Bool {
        column.sortKey != nil && sortOrder.key == column.sortKey
    }

    var body: some View {
        title
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: column.alignment)
            .contentShape(Rectangle())
            .foregroundStyle(isSorted || (isHovered && column.sortKey != nil) ? theme.text1 : theme.text3)
            .opacity(isLifted ? 0.4 : 1)
            .onHover { isHovered = $0 }
            .onTapGesture { sort() }
            .gesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .named(LogTableHeaderView.coordinateSpace))
                    .onChanged { value in onDragChanged(value.location) }
                    .onEnded { _ in onDragEnded() }
            )
            .help(column.sortKey == nil ? "Drag to move." : "Sort by \(column.title.lowercased()). Drag to move.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(column.title)
            .accessibilityValue(accessibilityValue)
            .accessibilityAddTraits(column.sortKey == nil ? [.isHeader] : [.isHeader, .isButton])
            .accessibilityAction { sort() }
            // VoiceOver cannot drag, so moving one place left or right is offered as an adjustment.
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: layoutStore.moveOnePlace(column.id, step: 1)
                case .decrement: layoutStore.moveOnePlace(column.id, step: -1)
                @unknown default: break
                }
            }
            .overlay(alignment: dropEdge == .leading ? .leading : .trailing) {
                if let dropEdge {
                    // Centered in the gap next to this title.
                    let shift = LogTableMetrics.columnSpacing / 2 + 1
                    Rectangle()
                        .fill(theme.accent)
                        .frame(width: 2)
                        .padding(.vertical, 4)
                        .offset(x: dropEdge == .leading ? -shift : shift)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: resizeEdge == .leading ? .leading : .trailing) {
                if let resizeEdge {
                    ColumnResizeHandle(column: column, edge: resizeEdge, layoutStore: layoutStore)
                }
            }
    }

    private var title: some View {
        HStack(spacing: 3) {
            if column.alignment == .trailing { arrow }
            Text(column.title)
                .lineLimit(1)
            if column.alignment != .trailing { arrow }
        }
    }

    @ViewBuilder
    private var arrow: some View {
        if isSorted {
            Image(systemName: sortOrder.ascending ? "arrow.up" : "arrow.down")
                .font(.system(size: 8, weight: .bold))
                .accessibilityHidden(true)
        }
    }

    private var accessibilityValue: String {
        let place = "Column \(position) of \(columnCount)"
        guard isSorted else { return place }
        return (sortOrder.ascending ? "Sorted ascending. " : "Sorted descending. ") + place
    }

    private func sort() {
        if let key = column.sortKey { onSort(key) }
    }
}

/// The thin line between two titles that resizes a column when dragged.
/// It turns into a wider accent line on hover and while dragging, like in the design.
private struct ColumnResizeHandle: View {
    let column: LogColumn
    let edge: HorizontalEdge
    @ObservedObject var layoutStore: LogColumnLayoutStore

    @Environment(\.theme) private var theme
    @State private var isHovered = false
    /// The column width when the drag started. nil when no drag is running.
    @State private var startWidth: CGFloat?

    private static let hitWidth: CGFloat = 9
    /// Steps used by VoiceOver to make the column wider or narrower.
    private static let accessibilityStep: Double = 10

    var body: some View {
        let isActive = isHovered || startWidth != nil
        Rectangle()
            .fill(isActive ? theme.accent : theme.line)
            .frame(width: isActive ? 2 : 1)
            .padding(.vertical, 5)
            .frame(width: Self.hitWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            // Moves the handle from the title edge to the middle of the gap next to it.
            .offset(x: (LogTableMetrics.columnSpacing + Self.hitWidth) / 2 * (edge == .trailing ? 1 : -1))
            .onHover { isHovered = $0 }
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = startWidth ?? column.width ?? 0
                        if startWidth == nil { startWidth = start }
                        // A handle on the left edge grows the column when dragged to the left.
                        let delta = value.translation.width * (edge == .trailing ? 1 : -1)
                        layoutStore.resize(column.id, to: Double(start + delta))
                    }
                    .onEnded { _ in
                        startWidth = nil
                        layoutStore.endResizing()
                    }
            )
            .onTapGesture(count: 2) {
                layoutStore.resetWidth(of: column.id)
            }
            .help("Drag to resize. Double-click to reset.")
            .accessibilityElement()
            .accessibilityLabel("Resize \(column.title)")
            .accessibilityValue("\(Int(column.width ?? 0)) points")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: layoutStore.adjustWidth(of: column.id, by: Self.accessibilityStep)
                case .decrement: layoutStore.adjustWidth(of: column.id, by: -Self.accessibilityStep)
                @unknown default: break
                }
            }
    }
}

/// The header's right-click menu: a check for each column, then Reset Columns.
/// Columns are listed in their default order, like in the design. A column that
/// cannot be hidden (Path, or the last one shown) is greyed out.
private struct LogColumnsMenu: View {
    @ObservedObject var layoutStore: LogColumnLayoutStore

    var body: some View {
        Section("Columns") {
            ForEach(LogColumn.all) { column in
                Toggle(column.title, isOn: Binding(
                    get: { !layoutStore.isHidden(column.id) },
                    set: { isShown in layoutStore.setHidden(!isShown, for: column.id) }
                ))
                .disabled(!layoutStore.canToggle(column.id))
            }
        }
        Divider()
        Button("Reset Columns") {
            layoutStore.reset()
        }
        .disabled(layoutStore.isDefault)
    }
}

/// One captured request as a table row.
struct LogTableRowView: View {
    let log: SnifLeafDomain.LogEntry
    let columns: [LogColumn]
    let isSelected: Bool
    /// Every second row gets a slightly different background, to help the eye follow a row.
    let isAlternate: Bool
    /// The current search text. Its first match in Host and Path gets a highlight.
    let highlightTerm: String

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
        .logTableLine(height: LogTableMetrics.rowHeight)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // One line that reads the visible cells in order, for VoiceOver.
    // Built by hand because a row that can be selected loses the text of its children.
    private var accessibilityText: String {
        columns.map { column -> String in
            switch column.id {
            case .time:
                let time = LogTableFormat.time(log.timestamp)
                return time.clock + time.milliseconds
            case .method: return log.method.uppercased()
            case .status: return String(log.statusCode)
            case .app: return log.processName ?? "Unknown"
            case .host: return log.host ?? ""
            case .path:
                let parts = LogTableFormat.pathAndQuery(for: log)
                return parts.path + parts.query
            case .latency: return LogTableFormat.latency(log.latency)
            case .requestSize: return LogTableFormat.bytes(log.requestSize)
            case .responseSize: return LogTableFormat.bytes(log.responseSize)
            }
        }
        .joined(separator: ", ")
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

        case .app:
            if let name = log.processName, !name.isEmpty {
                let tooltip = log.processId.map { "\(name) (PID \($0))" } ?? name
                Text(LogTableFormat.highlighted(
                    name,
                    term: highlightTerm,
                    color: theme.text2,
                    highlight: theme.searchHighlight
                ))
                    .font(.system(size: 11.5, weight: .medium))
                    .truncationMode(.tail)
                    .help(tooltip)
            } else {
                Text("Unknown")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3.opacity(0.6))
            }

        case .host:
            Text(LogTableFormat.highlighted(
                log.host ?? "",
                term: highlightTerm,
                color: theme.text2,
                highlight: theme.searchHighlight
            ))
                .truncationMode(.tail)
                .help(log.host ?? "")

        case .path:
            let parts = LogTableFormat.pathAndQuery(for: log)
            // Requests that failed (status 400 and up) show their path in the error color.
            let pathColor = log.statusCode >= 400 ? theme.errorText : theme.text1
            Text(
                LogTableFormat.highlighted(parts.path, term: highlightTerm, color: pathColor, highlight: theme.searchHighlight)
                    + LogTableFormat.highlighted(parts.query, term: highlightTerm, color: theme.text3, highlight: theme.searchHighlight)
            )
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
    /// The flexible column keeps its minimum width, so Path never disappears.
    @ViewBuilder
    func logColumnFrame(_ column: LogColumn) -> some View {
        if let width = column.width {
            frame(width: width, alignment: column.alignment)
        } else {
            frame(minWidth: column.minWidth, maxWidth: .infinity, alignment: column.alignment)
        }
    }

    /// Lays out the header or a row in exactly the width of the table.
    /// When the columns need more room than the table has, they start at the left edge
    /// and are cut off on the right, in the header and in every row the same way, so
    /// they stay lined up. The empty base view takes the table width; the columns sit
    /// in an overlay, which cannot make the line wider than the table.
    func logTableLine(height: CGFloat) -> some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay(alignment: .leading) { self }
            .clipped()
    }
}
