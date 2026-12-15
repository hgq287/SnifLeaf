//
//  NewRequestsBanner.swift
//  SnifLeaf-macOS
//
//  Counts the new requests the user has not seen yet, for the
//  "N new requests" banner above the log rows.
//

import Foundation

/// The rules for the "N new requests" banner. Plain value type, so it can be tested on its own.
///
/// A new log counts as unseen when the user cannot see it arrive:
/// - they have scrolled away from the top. The row is still inserted at the top and the
///   reading position code (#31) keeps the rows they are reading in place, so nothing jumps.
/// - the list uses a sort other than newest first. Then the row is not inserted at all,
///   because it has no fixed place in that order.
/// Coming back to the top in the default order shows the new rows, so the count goes away.
struct NewRequestsBanner: Equatable {
    /// What the list should do when the user clicks the banner.
    enum ShowAction: Equatable {
        /// The new rows are already in the list. Scroll up to them.
        case scrollToTop
        /// The new rows are not in the list. Go back to newest first (which reloads), then scroll up.
        case resetSortAndScrollToTop
    }

    private(set) var count = 0

    var isVisible: Bool { count > 0 }

    var title: String {
        count == 1 ? "1 new request" : "\(count) new requests"
    }

    /// A log that matches the current search and filters arrived.
    mutating func logArrived(isAtTop: Bool, isDefaultSort: Bool) {
        guard !isAtTop || !isDefaultSort else { return }
        count += 1
    }

    /// The user scrolled back to the top by hand. In the default order the new rows are now
    /// in view. In another order they are still not in the list, so the count stays.
    mutating func reachedTop(isDefaultSort: Bool) {
        if isDefaultSort { count = 0 }
    }

    /// The list was loaded again from the database (new search, filter, sort or a clear).
    /// The new rows are part of that load, so there is nothing left to announce.
    mutating func listReloaded() {
        count = 0
    }

    /// The user clicked the banner.
    mutating func show(isDefaultSort: Bool) -> ShowAction {
        count = 0
        return isDefaultSort ? .scrollToTop : .resetSortAndScrollToTop
    }
}
