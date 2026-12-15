//
//  LogListBodyView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 27/6/25.
//

import SwiftUI
import SnifLeafDomain

struct LogListBodyView: View {
    @ObservedObject var logListInteractor: LogListInteractor
    @Binding var selectedLog: SnifLeafDomain.LogEntry?

    // Remembers where the user is reading, so new logs at the top do not move the list.
    @State private var readingPosition = ReadingPosition()
    // Width of the table, used to hide the Request size column when space is short.
    @State private var tableWidth: CGFloat = 0
    @Environment(\.theme) private var theme

    // The user's column order, widths and hidden columns, saved between launches.
    @StateObject private var columnLayout = LogColumnLayoutStore()

    private var columns: [LogColumn] {
        LogColumn.resolved(layout: columnLayout.layout, tableWidth: tableWidth)
    }

    var body: some View {
        VStack(spacing: 0) {
            // The header is outside the scroll view, so it stays on top while the rows scroll.
            // It also stays above the empty states, like in the design.
            LogTableHeaderView(
                columns: columns,
                sortOrder: logListInteractor.sortOrder,
                onSort: { key in
                    logListInteractor.sort(by: key, ascendingFirst: key.ascendingFirst)
                },
                layoutStore: columnLayout
            )

            if let emptyState {
                LogListEmptyStateView(kind: emptyState) {
                    logListInteractor.clearFilters()
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(logListInteractor.logs.enumerated()), id: \.element.id) { index, log in
                                LogTableRowView(
                                    log: log,
                                    columns: columns,
                                    isSelected: selectedLog?.id == log.id,
                                    isAlternate: index % 2 == 1,
                                    highlightTerm: highlightTerm
                                )
                                .onGeometryChange(for: CGRect.self) { geometry in
                                    geometry.frame(in: .global)
                                } action: { frame in
                                    readingPosition.rowFrames[log.id] = frame
                                }
                                .onDisappear {
                                    readingPosition.rowFrames[log.id] = nil
                                }
                                .onTapGesture {
                                    selectedLog = log
                                }
                                // Lets VoiceOver and other assistive tools select the row too.
                                .accessibilityAction(.default) {
                                    selectedLog = log
                                }
                                .id(log.id)
                            }

                            if logListInteractor.hasMoreLogs && !logListInteractor.logs.isEmpty {
                                ProgressView("Loading next page...")
                                    .controlSize(.small)
                                    .onAppear {
                                        logListInteractor.loadNextPage()
                                    }
                                    // A new id after every page, so onAppear runs again when the
                                    // user reaches the end. Without it, a footer that was already on
                                    // screen during a reload would never ask for the next page.
                                    .id(logListInteractor.logs.count)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .padding(.bottom, 24)
                            } else if !logListInteractor.isLoading && !logListInteractor.logs.isEmpty {
                                Text("End of Logs")
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.text3)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                            }
                        }
                    }
                    .onGeometryChange(for: CGRect.self) { geometry in
                        geometry.frame(in: .global)
                    } action: { frame in
                        readingPosition.listFrame = frame
                    }
                    .onScrollGeometryChange(for: CGFloat.self) { geometry in
                        geometry.contentOffset.y + geometry.contentInsets.top
                    } action: { _, offsetY in
                        readingPosition.offsetY = offsetY
                    }
                    .onChange(of: logListInteractor.logs.first?.id) { oldFirstID, newFirstID in
                        keepReadingPosition(oldFirstID: oldFirstID, newFirstID: newFirstID, proxy: proxy)
                    }
                }
            }
        }
        .background(theme.bgContent)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.width
        } action: { width in
            tableWidth = width
        }
        .onChange(of: columnLayout.layout.hidden, initial: true) {
            keepSortOnShownColumn()
        }
    }

    // When the user hides the column the list is sorted by, the arrow would have nowhere
    // to go, so the list goes back to the default order, newest first.
    // The default order itself stays even when Time is hidden.
    // Columns left out only because the window is narrow do not count: the user did not
    // hide them, and the sort comes back into view when the window grows.
    private func keepSortOnShownColumn() {
        let sortOrder = logListInteractor.sortOrder
        guard sortOrder != .newestFirst,
              let column = LogColumn.column(for: sortOrder.key),
              columnLayout.isHidden(column.id) else { return }
        logListInteractor.resetSort()
    }

    /// Which empty state to show, or nil when there are rows or a page is still loading.
    private var emptyState: LogListEmptyStateView.Kind? {
        guard logListInteractor.logs.isEmpty, !logListInteractor.isLoading else { return nil }
        let isFiltering = !logListInteractor.searchText.isEmpty || logListInteractor.hostFilter != nil
        return isFiltering ? .noMatches : .noLogs
    }

    /// The search text as it is matched, used to highlight matches in the rows.
    private var highlightTerm: String {
        logListInteractor.searchText.trimmingCharacters(in: .whitespaces)
    }

    // New logs are inserted at the top of the list.
    // - If the user is at the top, do nothing, so the new logs stay in view.
    // - If the user has scrolled down, scroll back to the row they were reading,
    //   at the same place on screen.
    // Loading the next page adds rows at the bottom and keeps the first row, so it is ignored here.
    // A search, filter, sort or reload empties the list first, so the list is built again from the top.
    // With a sort other than newest first, new logs are not inserted, so this never runs for them.
    private func keepReadingPosition(oldFirstID: Int64?, newFirstID: Int64?, proxy: ScrollViewProxy) {
        guard oldFirstID != nil, newFirstID != nil, oldFirstID != newFirstID else { return }
        guard readingPosition.offsetY > ReadingPosition.topTolerance else { return }
        // Several logs can arrive before the list is redrawn. The first saved row is used for all of them.
        guard readingPosition.pendingAnchor == nil,
              let anchor = readingPosition.firstFullyVisibleRow() else { return }

        readingPosition.pendingAnchor = anchor
        // Wait until the list has added the new rows, then scroll.
        DispatchQueue.main.async {
            readingPosition.pendingAnchor = nil
            proxy.scrollTo(anchor.id, anchor: anchor.unitPoint)
        }
    }
}

// Scroll data for the log list. This is a class on purpose:
// it changes on every scroll step and must not redraw the view.
private final class ReadingPosition {
    // Below this scroll offset the user is treated as being at the top.
    static let topTolerance: CGFloat = 4

    struct Anchor {
        let id: Int64?
        // Where the row should be placed in the visible area. See firstFullyVisibleRow().
        let unitPoint: UnitPoint
    }

    var offsetY: CGFloat = 0
    var listFrame: CGRect = .zero
    // Frames of the rows that are on screen now, in window coordinates.
    var rowFrames: [Int64?: CGRect] = [:]
    var pendingAnchor: Anchor?

    // Returns the first row whose top edge is visible, and where it sits on screen.
    // scrollTo(_:anchor:) lines up the same unit point of the row and of the visible area.
    // For a row of height h whose top is at distance t from the top of the visible area
    // of height H, that point is y = t / (H - h).
    func firstFullyVisibleRow() -> Anchor? {
        let visibleTop = listFrame.minY
        guard let row = rowFrames
            .filter({ $0.value.minY >= visibleTop - 0.5 })
            .min(by: { $0.value.minY < $1.value.minY }) else { return nil }

        let distanceFromTop = row.value.minY - visibleTop
        let freeHeight = listFrame.height - row.value.height
        let y = freeHeight > 0 ? min(max(distanceFromTop / freeHeight, 0), 1) : 0
        return Anchor(id: row.key, unitPoint: UnitPoint(x: 0, y: y))
    }
}


