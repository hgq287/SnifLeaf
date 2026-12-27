//
//  LogListView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 29/5/25.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Shared
import SnifLeafDomain

enum LogListFocus: Hashable {
    case search
    case table
}

struct LogListView: View {
    var onOpenAppCapture: (() -> Void)? = nil
    var onOpenProxyControl: (() -> Void)? = nil

    @EnvironmentObject var logListInteractor: LogListInteractor
    @EnvironmentObject var appState: AppState
    @Environment(\.theme) private var theme

    @FocusState private var focus: LogListFocus?
    @State private var selectedLog: SnifLeafDomain.LogEntry?
    @State private var selectedFullLog: SnifLeafDomain.LogEntry?
    @State private var inspectorTab: InspectorTab = .summary
    @AppStorage(InspectorStorageKey.hidden) private var isInspectorHidden = false

    @State private var exportTargetLog: SnifLeafDomain.LogEntry?
    @State private var replayTarget: ReplaySheetTarget?
    @State private var compareTargetLog: SnifLeafDomain.LogEntry?
    @State private var pendingDeleteLog: SnifLeafDomain.LogEntry?
    @State private var copyToastText: String?

    private struct ReplaySheetTarget: Identifiable {
        let id = UUID()
        let log: SnifLeafDomain.LogEntry
        let isDuplicate: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            LogListHeaderView(
                logListInteractor: logListInteractor,
                focus: $focus,
                onMoveToTable: moveFocusToTable,
                onSaveSession: saveSessionArchive,
                onOpenSession: openSessionArchive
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
                                onDelete: { pendingDeleteLog = log },
                                onReplay: { replayTarget = ReplaySheetTarget(log: log, isDuplicate: false) },
                                onDuplicate: { replayTarget = ReplaySheetTarget(log: log, isDuplicate: true) },
                                onCompare: { compareTargetLog = log }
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
        .onChange(of: logListInteractor.focusedLogID) { _, newID in
            guard let targetID = newID else { return }
            logListInteractor.focusedLogID = nil
            Task { @MainActor in
                if let match = logListInteractor.logs.first(where: { $0.id == targetID }) {
                    selectedLog = match
                } else if let full = await logListInteractor.loadFullEntry(id: targetID) {
                    selectedLog = full
                    selectedFullLog = full
                }
            }
        }
        .sheet(item: $replayTarget) { target in
            ReplayRequestSheet(
                log: target.log,
                isDuplicate: target.isDuplicate,
                onSaveLog: { entry in
                    await logListInteractor.saveReplayedLog(entry)
                }
            )
        }
        .sheet(item: $compareTargetLog) { leftLog in
            RequestDiffView(
                left: leftLog,
                candidates: logListInteractor.logs,
                loadFullEntry: { id in await logListInteractor.loadFullEntry(id: id) }
            )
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
            .buttonStyle(SnifLeafPrimaryButtonStyle(compact: true))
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

    private func saveSessionArchive() {
        Task { @MainActor in
            let ids = logListInteractor.logs.compactMap { $0.id }
            guard !ids.isEmpty else {
                showToast("No requests loaded to save.")
                return
            }
            let full = await logListInteractor.loadFullEntries(ids: ids)
            let entries = full.isEmpty ? logListInteractor.logs : full
            let panel = NSSavePanel()
            panel.canCreateDirectories = true
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            panel.nameFieldStringValue = "session-\(formatter.string(from: Date())).\(SessionArchiveService.fileExtension)"
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                let data = try SessionArchiveService.encode(entries)
                try data.write(to: url, options: .atomic)
                showToast("Saved \(entries.count) requests to \(url.lastPathComponent)")
            } catch {
                showToast("Could not save session: \(error.localizedDescription)")
            }
        }
    }

    private func openSessionArchive() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            do {
                let data = try Data(contentsOf: url)
                let archive = try SessionArchiveService.decode(from: data)
                let imported = try await logListInteractor.importSessionEntries(archive.entries)
                showToast("Imported \(imported) requests from \(url.lastPathComponent)")
            } catch {
                showToast("Could not open session: \(error.localizedDescription)")
            }
        }
    }

    private func showToast(_ message: String) {
        copyToastText = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if copyToastText == message {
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
