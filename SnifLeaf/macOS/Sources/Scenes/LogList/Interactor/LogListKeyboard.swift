//
//  LogListKeyboard.swift
//  SnifLeaf-macOS
//
//  The decisions behind the Live Logs keyboard shortcuts, kept apart from the views
//  so they can be tested.
//

import Foundation

enum LogListKeyboard {
    /// What Escape does in the log list.
    enum EscapeAction: Equatable {
        case clearSearch
        case clearFilters
        case nothing
    }

    /// Escape takes away one layer at a time: first the search text, then the
    /// method, status and host filters. A second press clears what the first one left.
    static func escapeAction(searchText: String, hasFilters: Bool) -> EscapeAction {
        if !searchText.isEmpty { return .clearSearch }
        if hasFilters { return .clearFilters }
        return .nothing
    }

    /// The row to select after pressing Up (step -1) or Down (step 1).
    ///
    /// With no selection, or a selection that is no longer in the list, both keys pick the
    /// first row, which is the newest one in the default order. At the first or last row the
    /// selection stays where it is, it does not wrap around.
    /// Returns nil only when the list is empty.
    static func selection<ID: Equatable>(after current: ID?, step: Int, in ids: [ID]) -> ID? {
        guard !ids.isEmpty else { return nil }
        guard let current, let index = ids.firstIndex(of: current) else { return ids[0] }
        let next = min(max(index + step, 0), ids.count - 1)
        return ids[next]
    }
}
