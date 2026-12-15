//
//  LogColumnLayoutStore.swift
//  SnifLeaf-macOS
//
//  Holds the Live Logs column layout for the views and saves it to UserDefaults.
//  The rules live in LogColumnLayout. This class only applies them and saves.
//

import Foundation
import Combine

@MainActor
final class LogColumnLayoutStore: ObservableObject {
    /// The UserDefaults key. The value is the JSON from LogColumnLayout.encoded().
    static let defaultsKey = "LiveLogs.ColumnLayout"

    @Published private(set) var layout: LogColumnLayout
    let specs: [ColumnSpec]
    private let defaults: UserDefaults
    /// True while a resize drag is running. The layout changes on every mouse move then,
    /// so it is saved once, when the drag ends.
    private var isResizing = false

    init(specs: [ColumnSpec] = LogColumn.specs, defaults: UserDefaults = .standard) {
        self.specs = specs
        self.defaults = defaults
        self.layout = LogColumnLayout.decode(defaults.data(forKey: Self.defaultsKey), for: specs)
    }

    var isDefault: Bool {
        layout == LogColumnLayout.defaults(for: specs)
    }

    func isHidden(_ id: LogColumnID) -> Bool {
        layout.isHidden(id.rawValue)
    }

    /// True when the menu may change this column: a hidden column can always be shown again,
    /// a shown column only when it can be hidden.
    func canToggle(_ id: LogColumnID) -> Bool {
        layout.isHidden(id.rawValue) || layout.canHide(id.rawValue, in: specs)
    }

    /// Changes a width during a drag. Call endResizing() when the drag ends.
    func resize(_ id: LogColumnID, to width: Double) {
        isResizing = true
        layout.setWidth(width, for: id.rawValue, in: specs)
    }

    func endResizing() {
        isResizing = false
        save()
    }

    /// Changes a width in one step, for VoiceOver.
    func adjustWidth(of id: LogColumnID, by delta: Double) {
        guard let width = layout.width(of: id.rawValue, in: specs) else { return }
        update { $0.setWidth(width + delta, for: id.rawValue, in: specs) }
    }

    func resetWidth(of id: LogColumnID) {
        update { $0.resetWidth(of: id.rawValue) }
    }

    func move(_ id: LogColumnID, nextTo target: LogColumnID, after: Bool) {
        update { $0.move(id.rawValue, nextTo: target.rawValue, after: after) }
    }

    func moveOnePlace(_ id: LogColumnID, step: Int) {
        update { $0.moveOnePlace(id.rawValue, step: step) }
    }

    func setHidden(_ isHidden: Bool, for id: LogColumnID) {
        update { $0.setHidden(isHidden, for: id.rawValue, in: specs) }
    }

    func reset() {
        update { $0 = LogColumnLayout.defaults(for: specs) }
    }

    private func update(_ change: (inout LogColumnLayout) -> Void) {
        var newLayout = layout
        change(&newLayout)
        guard newLayout != layout else { return }
        layout = newLayout
        save()
    }

    private func save() {
        guard !isResizing else { return }
        if isDefault {
            // Nothing to remember. Removing the key also clears any old or broken value.
            defaults.removeObject(forKey: Self.defaultsKey)
        } else if let data = layout.encoded() {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
