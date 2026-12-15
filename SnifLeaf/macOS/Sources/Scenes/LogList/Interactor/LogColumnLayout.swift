//
//  LogColumnLayout.swift
//  SnifLeaf-macOS
//
//  The user's column layout for the Live Logs table: column order, widths and
//  which columns are hidden. This file uses Foundation only, so the rules can be
//  unit tested without the app or SwiftUI. The test target compiles it directly.
//

import Foundation

/// What the layout rules need to know about one column.
struct ColumnSpec: Equatable {
    let id: String
    /// Default width in points. nil means the column is flexible: it takes the space
    /// that is left and cannot be resized by hand.
    let defaultWidth: Double?
    let minWidth: Double
    let maxWidth: Double
    /// A required column can never be hidden.
    let isRequired: Bool

    var isFlexible: Bool { defaultWidth == nil }

    /// Keeps a width between the column's minimum and maximum.
    func clamp(_ width: Double) -> Double {
        min(max(width, minWidth), maxWidth)
    }
}

/// A plain value. Every change goes through a method that keeps the layout valid
/// for a list of column specs, so the views never see a broken layout.
struct LogColumnLayout: Codable, Equatable {
    /// Raise this when the stored format changes in a way old data cannot be read.
    /// Stored data with any other version is ignored and the defaults are used.
    static let currentVersion = 1

    var version: Int
    /// Every known column id, shown or hidden, in display order.
    var order: [String]
    /// Widths the user has changed. A column without an entry uses its default width.
    var widths: [String: Double]
    /// Ids of hidden columns. An array, not a set, so the stored data stays stable.
    var hidden: [String]

    static func defaults(for specs: [ColumnSpec]) -> LogColumnLayout {
        LogColumnLayout(version: currentVersion, order: specs.map(\.id), widths: [:], hidden: [])
    }

    // MARK: - Reading

    /// The ids to draw, in order.
    var visibleIDs: [String] {
        order.filter { !hidden.contains($0) }
    }

    func isHidden(_ id: String) -> Bool {
        hidden.contains(id)
    }

    /// The width to draw a column at, or nil for a flexible or unknown column.
    func width(of id: String, in specs: [ColumnSpec]) -> Double? {
        guard let spec = specs.first(where: { $0.id == id }),
              let defaultWidth = spec.defaultWidth else { return nil }
        return spec.clamp(widths[id] ?? defaultWidth)
    }

    /// A column can be hidden when it is shown, not required, and not the last one shown.
    func canHide(_ id: String, in specs: [ColumnSpec]) -> Bool {
        guard let spec = specs.first(where: { $0.id == id }),
              !spec.isRequired,
              !hidden.contains(id) else { return false }
        return visibleIDs.count > 1
    }

    // MARK: - Changes

    /// Sets a column width, kept between its minimum and maximum and rounded to whole points.
    /// A width equal to the default is not stored, so the layout stays equal to the defaults.
    mutating func setWidth(_ width: Double, for id: String, in specs: [ColumnSpec]) {
        guard width.isFinite,
              let spec = specs.first(where: { $0.id == id }),
              let defaultWidth = spec.defaultWidth else { return }
        let clamped = spec.clamp(width).rounded()
        widths[id] = clamped == defaultWidth ? nil : clamped
    }

    mutating func resetWidth(of id: String) {
        widths[id] = nil
    }

    /// Moves a column next to another one, before it or after it.
    /// Hidden columns keep their places in the order.
    mutating func move(_ id: String, nextTo target: String, after: Bool) {
        guard id != target, order.contains(id), order.contains(target) else { return }
        order.removeAll { $0 == id }
        guard let targetIndex = order.firstIndex(of: target) else { return }
        order.insert(id, at: targetIndex + (after ? 1 : 0))
    }

    /// Moves a column one shown place to the left (negative step) or right (positive step).
    /// Used by VoiceOver, where dragging is not possible.
    mutating func moveOnePlace(_ id: String, step: Int) {
        let visible = visibleIDs
        guard step != 0, let index = visible.firstIndex(of: id) else { return }
        let targetIndex = index + (step > 0 ? 1 : -1)
        guard visible.indices.contains(targetIndex) else { return }
        move(id, nextTo: visible[targetIndex], after: step > 0)
    }

    /// Shows or hides a column. Returns false when the change is not allowed,
    /// for example hiding a required column or the last column shown.
    @discardableResult
    mutating func setHidden(_ isHidden: Bool, for id: String, in specs: [ColumnSpec]) -> Bool {
        if isHidden {
            guard canHide(id, in: specs) else { return false }
            hidden.append(id)
        } else {
            guard hidden.contains(id) else { return false }
            hidden.removeAll { $0 == id }
        }
        return true
    }

    // MARK: - Repair

    /// Returns a copy that is valid for the given specs:
    /// - unknown and repeated ids are dropped,
    /// - columns the layout does not know are added after the column that comes before them by default,
    /// - widths are kept between the minimum and maximum, and bad numbers are dropped,
    /// - required columns are shown, and at least one column is always shown.
    func normalized(for specs: [ColumnSpec]) -> LogColumnLayout {
        let known = Set(specs.map(\.id))

        var newOrder: [String] = []
        for id in order where known.contains(id) && !newOrder.contains(id) {
            newOrder.append(id)
        }
        for (index, spec) in specs.enumerated() where !newOrder.contains(spec.id) {
            let previous = specs[..<index].last { newOrder.contains($0.id) }
            if let previous, let previousIndex = newOrder.firstIndex(of: previous.id) {
                newOrder.insert(spec.id, at: previousIndex + 1)
            } else {
                newOrder.insert(spec.id, at: 0)
            }
        }

        var newWidths: [String: Double] = [:]
        for (id, width) in widths {
            guard width.isFinite,
                  let spec = specs.first(where: { $0.id == id }),
                  let defaultWidth = spec.defaultWidth else { continue }
            let clamped = spec.clamp(width).rounded()
            if clamped != defaultWidth { newWidths[id] = clamped }
        }

        var newHidden: [String] = []
        for id in hidden where known.contains(id) && !newHidden.contains(id) {
            if specs.first(where: { $0.id == id })?.isRequired == true { continue }
            newHidden.append(id)
        }
        if !newOrder.isEmpty, newHidden.count >= newOrder.count {
            newHidden.removeAll { $0 == newOrder[0] }
        }

        return LogColumnLayout(version: Self.currentVersion, order: newOrder, widths: newWidths, hidden: newHidden)
    }

    // MARK: - Storage

    /// Reads a stored layout. Missing data, data that cannot be decoded, or data
    /// from another version all give the defaults. Anything else is repaired with normalized(for:).
    static func decode(_ data: Data?, for specs: [ColumnSpec]) -> LogColumnLayout {
        guard let data,
              let stored = try? JSONDecoder().decode(LogColumnLayout.self, from: data),
              stored.version == currentVersion else {
            return defaults(for: specs)
        }
        return stored.normalized(for: specs)
    }

    func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }
}
