//
//  ExportLogsSheet.swift
//  SnifLeaf-macOS
//
//  Sheet for exporting one request or the currently visible requests as JSON or cURL.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SnifLeafDomain

struct ExportLogsSheet: View {
    let selectedLog: SnifLeafDomain.LogEntry
    let visibleCount: Int
    let loadEntries: (LogExportScope) async -> [SnifLeafDomain.LogEntry]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    @State private var format: LogExportFormat = .json
    @State private var scope: LogExportScope = .selected
    @State private var isExporting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Export Requests")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Text("Save captured requests to a local file on this Mac.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Format")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.text2)
                        .frame(width: 72, alignment: .leading)
                    InspectorSegmented(
                        items: LogExportFormat.allCases.map { .init(option: $0, title: $0.title) },
                        selection: $format,
                        accessibilityLabel: "Export format"
                    )
                }

                HStack {
                    Text("Requests")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.text2)
                        .frame(width: 72, alignment: .leading)
                    InspectorSegmented(
                        items: [
                            .init(option: LogExportScope.selected, title: "This request"),
                            .init(option: LogExportScope.visible, title: "\(visibleCount) shown"),
                        ],
                        selection: $scope,
                        accessibilityLabel: "Requests to export"
                    )
                }
            }
            .padding(12)
            .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))

            HStack(spacing: 8) {
                Image(systemName: "lock.shield")
                    .foregroundStyle(theme.text3)
                Text("Exported files stay on this Mac. Sensitive headers stay redacted when redaction is enabled.")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.bgRaised2, in: RoundedRectangle(cornerRadius: 8))

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.errorText)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(SnifLeafSecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(isExporting ? "Exporting..." : "Export...") {
                    runExport()
                }
                .buttonStyle(SnifLeafPrimaryButtonStyle())
                .disabled(isExporting)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(theme.bgRaised)
    }

    private func runExport() {
        isExporting = true
        errorMessage = nil

        Task { @MainActor in
            let entries = await loadEntries(scope)
            guard !entries.isEmpty else {
                errorMessage = "No requests available to export."
                isExporting = false
                return
            }

            let panel = NSSavePanel()
            panel.canCreateDirectories = true
            panel.nameFieldStringValue = defaultFileName()
            panel.allowedContentTypes = (format == .json || format == .har) ? [.json] : [.shellScript, .plainText]

            let response = panel.runModal()
            guard response == .OK, let destination = panel.url else {
                isExporting = false
                return
            }

            do {
                let output: String
                switch format {
                case .json:
                    output = try LogExportFormatter.jsonString(for: entries)
                case .har:
                    output = try HARFormatter.harJSONString(for: entries)
                case .curl:
                    output = entries.count == 1
                        ? LogExportFormatter.curlCommand(for: entries[0]) + "\n"
                        : LogExportFormatter.curlScript(for: entries)
                }
                try output.write(to: destination, atomically: true, encoding: .utf8)
                isExporting = false
                dismiss()
            } catch {
                errorMessage = "Could not save file: \(error.localizedDescription)"
                isExporting = false
            }
        }
    }

    private func defaultFileName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: selectedLog.timestamp)
        return "snifleaf-\(stamp).\(format.fileExtension)"
    }
}
