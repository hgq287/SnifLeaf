//
//  LogListCommands.swift
//  SnifLeaf-macOS
//
//  Menu bar commands for Live Logs, so the shortcuts work from anywhere in the
//  window and are listed in the menus.
//

import SwiftUI

/// What the Live Logs screen offers to the menu bar while it is on screen.
struct LogListCommandActions {
    let focusSearch: () -> Void
    let clearAllLogs: () -> Void
}

private struct LogListCommandsKey: FocusedValueKey {
    typealias Value = LogListCommandActions
}

extension FocusedValues {
    var logListCommands: LogListCommandActions? {
        get { self[LogListCommandsKey.self] }
        set { self[LogListCommandsKey.self] = newValue }
    }
}

/// Adds "Find in Logs" (Command-F) and "Clear All Logs..." (Command-K) to the Edit menu.
/// Both are greyed out when Live Logs is not the screen on show.
///
/// Command-K was picked for clearing because macOS gives it no meaning in text fields,
/// while Command-Delete deletes text in the search field.
struct LogListCommands: Commands {
    @FocusedValue(\.logListCommands) private var actions

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Divider()
            Button("Find in Logs") {
                actions?.focusSearch()
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(actions == nil)

            Button("Clear All Logs...") {
                actions?.clearAllLogs()
            }
            .keyboardShortcut("k", modifiers: .command)
            .disabled(actions == nil)
        }
    }
}
