//
//  InspectorState.swift
//  SnifLeaf-macOS
//
//  The inspector settings that are kept between launches: which sections are
//  folded, Pretty or Raw for bodies, and whether the inspector is shown at all.
//  Plain values that read and write simple strings, so they are easy to test.
//

import Foundation

/// The tabs of the inspector. New tabs (Timing, Cookies) can be added here.
enum InspectorTab: String, CaseIterable, Identifiable {
    case summary
    case request
    case response

    var id: String { rawValue }

    var title: String {
        switch self {
        case .summary: return "Summary"
        case .request: return "Request"
        case .response: return "Response"
        }
    }
}

/// Every foldable section of the inspector. The raw values are saved, so do not rename them.
enum InspectorSection: String, CaseIterable {
    case general
    case summaryQuery
    case requestHeaders
    case requestQuery
    case requestBody
    case responseHeaders
    case responseBody
}

/// Which sections are folded. All sections start open.
///
/// Saved as a comma separated list of section names, for example "requestHeaders,responseBody".
/// Unknown names (from a newer or older version) are ignored when reading.
struct InspectorCollapseState: Equatable {
    private(set) var collapsed: Set<InspectorSection> = []

    init(collapsed: Set<InspectorSection> = []) {
        self.collapsed = collapsed
    }

    init(stored: String) {
        let names = stored.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        collapsed = Set(names.compactMap(InspectorSection.init(rawValue:)))
    }

    /// The text to save. Sorted, so the same state always gives the same text.
    var stored: String {
        collapsed.map(\.rawValue).sorted().joined(separator: ",")
    }

    func isCollapsed(_ section: InspectorSection) -> Bool {
        collapsed.contains(section)
    }

    mutating func toggle(_ section: InspectorSection) {
        if collapsed.contains(section) { collapsed.remove(section) } else { collapsed.insert(section) }
    }
}

/// How JSON bodies are shown.
enum BodyDisplayMode: String, CaseIterable {
    case pretty
    case raw

    var title: String { self == .pretty ? "Pretty" : "Raw" }

    /// Reads a saved value. Anything unknown means Pretty, the default.
    init(stored: String) {
        self = BodyDisplayMode(rawValue: stored) ?? .pretty
    }
}

/// The keys these settings are saved under in UserDefaults.
enum InspectorStorageKey {
    static let hidden = "LiveLogs.Inspector.Hidden"
    static let collapsedSections = "LiveLogs.Inspector.CollapsedSections"
    static let bodyMode = "LiveLogs.Inspector.BodyMode"
}

/// Decides whether the inspector keeps showing a log after the list was loaded again.
///
/// A reload (new search, filter or a clear) can drop the selected row from the list.
/// - If the row is still on screen, keep it.
/// - If the database is now empty (Clear All Logs), the log is gone: clear the inspector.
/// - If the row is not on screen but still matches the search and filters, keep it.
///   It may simply be on a later page that is not loaded yet.
/// - Otherwise the log no longer belongs to the list, so clear the inspector.
enum InspectorSelectionPolicy {
    static func keepsSelection(isInList: Bool, matchesFilters: Bool, totalCount: Int) -> Bool {
        if isInList { return true }
        if totalCount == 0 { return false }
        return matchesFilters
    }
}
