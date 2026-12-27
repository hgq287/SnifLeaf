//
//  LogListHeaderView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 27/6/25.
//
//  The filter bar above the log table: search, method and status chips,
//  the host filter chip and Clear All Logs.
//

import SwiftUI
import SnifLeafDomain

struct LogListHeaderView: View {
    @ObservedObject var logListInteractor: LogListInteractor
    var focus: FocusState<LogListFocus?>.Binding
    /// Down arrow in the search field moves to the table and selects a row.
    var onMoveToTable: () -> Void
    var onSaveSession: (() -> Void)? = nil
    var onOpenSession: (() -> Void)? = nil

    @Environment(\.theme) private var theme

    var body: some View {
        // One line when the window is wide enough, otherwise the chips get their own line.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                searchField
                bodiesToggle
                separator
                LogFilterChipsView(logListInteractor: logListInteractor)
                    .fixedSize()
                Spacer(minLength: 8)
                sessionMenu
                clearButton
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    searchField
                    bodiesToggle
                    Spacer(minLength: 8)
                    sessionMenu
                    clearButton
                }
                LogFilterChipsView(logListInteractor: logListInteractor)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.bgContent)
        .confirmationDialog(
            "Clear all logs?",
            isPresented: $logListInteractor.isClearConfirmationShown,
            titleVisibility: .visible
        ) {
            Button("Clear All Logs", role: .destructive) {
                logListInteractor.confirmClearAll()
            }
            // Return picks Cancel, so a stray key press never clears the logs.
            Button("Cancel", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(clearMessage)
        }
    }

    private var clearMessage: String {
        let count = logListInteractor.clearConfirmationCount
        let requests = count == 1 ? "1 captured request" : "\(count) captured requests"
        return "This removes all \(requests) from SnifLeaf. You cannot undo this."
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(theme.text3)
                .accessibilityHidden(true)

            TextField("Search URL, app, method or status", text: $logListInteractor.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused(focus, equals: .search)
                .onKeyPress(.downArrow) {
                    onMoveToTable()
                    return .handled
                }

            if !logListInteractor.searchText.isEmpty {
                Button {
                    logListInteractor.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.text3)
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .frame(minWidth: 180, idealWidth: 260, maxWidth: 260)
        .frame(height: 26)
        .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(focus.wrappedValue == .search ? theme.lineFocus : theme.lineStrong, lineWidth: 1)
        )
    }

    private var bodiesToggle: some View {
        Toggle(isOn: $logListInteractor.chipFilter.searchBodies) {
            Text("Bodies")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(logListInteractor.chipFilter.searchBodies ? theme.text1 : theme.text2)
        }
        .toggleStyle(.checkbox)
        .help("Also search inside request and response bodies")
        .fixedSize()
    }

    @ViewBuilder
    private var sessionMenu: some View {
        if onSaveSession != nil || onOpenSession != nil {
            Menu {
                if let onSaveSession {
                    Button {
                        onSaveSession()
                    } label: {
                        Label("Save Session...", systemImage: "square.and.arrow.down")
                    }
                }
                if let onOpenSession {
                    Button {
                        onOpenSession()
                    } label: {
                        Label("Open Session...", systemImage: "folder")
                    }
                }
            } label: {
                Label("Session", systemImage: "archivebox")
                    .font(.system(size: 12))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private var separator: some View {
        Rectangle()
            .fill(theme.line)
            .frame(width: 1, height: 16)
            .accessibilityHidden(true)
    }

    private var clearButton: some View {
        Button(role: .destructive) {
            logListInteractor.requestClearAll()
        } label: {
            Label("Clear All Logs", systemImage: "trash")
                .font(.system(size: 12))
                .foregroundStyle(theme.danger)
        }
        .buttonStyle(.bordered)
        .help("Clear All Logs (Command-K)")
        .fixedSize()
    }
}
