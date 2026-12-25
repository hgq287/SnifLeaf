//
//  LogListView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 29/5/25.
//

import SwiftUI
import AppKit
import Shared
import SnifLeafDomain

enum LogListFocus: Hashable {
    case search
    case table
}

struct LogListView: View {
    @EnvironmentObject var logListInteractor: LogListInteractor
    @Environment(\.theme) private var theme

    @FocusState private var focus: LogListFocus?
    @State private var selectedLog: SnifLeafDomain.LogEntry?
    @State private var selectedFullLog: SnifLeafDomain.LogEntry?
    @State private var inspectorTab: InspectorTab = .summary
    @AppStorage(InspectorStorageKey.hidden) private var isInspectorHidden = false

    @State private var exportTargetLog: SnifLeafDomain.LogEntry?
    @State private var pendingDeleteLog: SnifLeafDomain.LogEntry?
    @State private var copyToastText: String?

    var body: some View {
        VStack(spacing: 0) {
            LogListHeaderView(
                logListInteractor: logListInteractor,
                focus: $focus,
                onMoveToTable: moveFocusToTable
            )
            .frame(maxWidth: .infinity)

            Divider()

            if let undoMessage = logListInteractor.undoBannerMessage {
                undoBanner(undoMessage)
            } else if let copyToastText {
                copyToastBanner(copyToastText)
            }

            HSplitView {
                LogListBodyView(
                    logListInteractor: logListInteractor,
                    selectedLog: $selectedLog,
                    focus: $focus,
                    onCopyAsCurl: copyAsCurl,
                    onExport: { exportTargetLog = $0 },
                    onRequestDelete: { pendingDeleteLog = $0 }
                )
                .frame(minWidth: 450)
                .layoutPriority(1)

                if !isInspectorHidden {
                    Group {
                        if let log = activeDetailLog {
                            LogDetailView(
                                log: log,
                                tab: $inspectorTab,
                                onCopyAsCurl: { copyAsCurl(log) },
                                onExport: { exportTargetLog = log },
                                onDelete: { pendingDeleteLog = log }
                            )
                        } else {
                            EmptyDetailView()
                        }
                    }
                    .frame(minWidth: 300, idealWidth: 400, maxWidth: 640, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: [])
        .navigationTitle("Live Network Logs")
        .onExitCommand {
            logListInteractor.handleEscape()
        }
        .focusedSceneValue(\.logListCommands, LogListCommandActions(
            focusSearch: { focus = .search },
            clearAllLogs: { logListInteractor.requestClearAll() },
            toggleInspector: { isInspectorHidden.toggle() },
            isInspectorHidden: isInspectorHidden
        ))
        .onChange(of: logListInteractor.completedReloads) {
            guard let log = selectedLog, !logListInteractor.keepsSelection(log) else { return }
            selectedLog = nil
            selectedFullLog = nil
        }
        .task(id: selectedLog?.id) {
            guard let summary = selectedLog, let id = summary.id else {
                selectedFullLog = nil
                return
            }
            // Fetch full entry (including bodies) only when a row is selected.
            if let full = await logListInteractor.loadFullEntry(id: id) {
                guard !Task.isCancelled else { return }
                selectedFullLog = full
            } else {
                selectedFullLog = summary
            }
        }
        .sheet(item: $exportTargetLog) { target in
            ExportLogsSheet(
                selectedLog: target,
                visibleCount: logListInteractor.logs.count,
                loadEntries: { scope in
                    switch scope {
                    case .selected:
                        if let id = target.id, let full = await logListInteractor.loadFullEntry(id: id) {
                            return [full]
                        }
                        return [target]
                    case .visible:
                        let ids = logListInteractor.logs.compactMap { $0.id }
                        let full = await logListInteractor.loadFullEntries(ids: ids)
                        return full.isEmpty ? logListInteractor.logs : full
                    }
                }
            )
        }
        .confirmationDialog(
            "Delete this request?",
            isPresented: Binding(
                get: { pendingDeleteLog != nil },
                set: { if !$0 { pendingDeleteLog = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let target = pendingDeleteLog, let id = target.id {
                    if selectedLog?.id == id {
                        selectedLog = nil
                        selectedFullLog = nil
                    }
                    logListInteractor.deleteLogs(ids: [id])
                }
                pendingDeleteLog = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDeleteLog = nil
            }
        } message: {
            if let target = pendingDeleteLog {
                Text("\(target.method) \(target.url). You can undo right after deleting.")
            }
        }
    }

    private var activeDetailLog: SnifLeafDomain.LogEntry? {
        guard let summary = selectedLog else { return nil }
        if let full = selectedFullLog, full.id == summary.id {
            return full
        }
        return summary
    }

    private func undoBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(theme.text1)
            Button("Undo") {
                logListInteractor.undoLastDelete()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Spacer()
            Button {
                logListInteractor.dismissUndoBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.text3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(theme.bgRaised2)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
    }

    private func copyToastBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(theme.accentText)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(theme.text1)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(theme.bgRaised2)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
    }

    private func copyAsCurl(_ log: SnifLeafDomain.LogEntry) {
        Task { @MainActor in
            let full: SnifLeafDomain.LogEntry
            if log.requestBodyContent == nil, log.requestSize > 0, let id = log.id,
               let loaded = await logListInteractor.loadFullEntry(id: id) {
                full = loaded
            } else {
                full = log
            }
            let command = LogExportFormatter.curlCommand(for: full)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
            copyToastText = "Copied cURL command for \(full.method) \(full.path ?? full.url)"
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if copyToastText?.contains(full.method) == true {
                copyToastText = nil
            }
        }
    }

    private func moveFocusToTable() {
        if selectedLog == nil {
            selectedLog = logListInteractor.logs.first
        }
        focus = .table
    }
}

#if DEBUG
struct LogListView_Previews: PreviewProvider {
    static var previews: some View {
        LogListView()
            .environmentObject(PreviewHelpers.makeLogListInteractor())
            .previewDisplayName("Log List View")
    }
}
#endif
