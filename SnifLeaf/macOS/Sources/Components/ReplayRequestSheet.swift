//
//  ReplayRequestSheet.swift
//  SnifLeaf-macOS
//
//  Editable preview sheet for Replay and Duplicate. Never sends a request silently.
//

import SwiftUI
import Shared
import SnifLeafDomain

struct ReplayRequestSheet: View {
    let title: String
    let onSaveLog: (SnifLeafDomain.LogEntry) async -> Void

    @State private var draft: ReplayRequestDraft
    @State private var isSending = false
    @State private var response: ReplayResponseResult?
    @State private var errorMessage: String?
    @State private var savedNotice = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    private let service = RequestReplayService()
    private let methods = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]

    init(
        log: SnifLeafDomain.LogEntry,
        isDuplicate: Bool = false,
        onSaveLog: @escaping (SnifLeafDomain.LogEntry) async -> Void
    ) {
        self.title = isDuplicate ? "Duplicate & Edit Request" : "Replay Request"
        self.onSaveLog = onSaveLog
        _draft = State(initialValue: ReplayRequestDraft(from: log))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.text1)
                    Text("Check the request. Nothing is sent until you press Send.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text2)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            if draft.hadRedactedHeaders {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(theme.warn)
                    Text("Some headers were redacted when captured. Replace any [redacted] values if the endpoint needs auth.")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.text1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            // Method and URL
            HStack(spacing: 8) {
                Picker("Method", selection: $draft.method) {
                    ForEach(methods, id: \.self) { m in
                        Text(m).tag(m)
                    }
                }
                .labelsHidden()
                .frame(width: 96)

                TextField("https://api.example.com/v1/resource", text: $draft.urlString)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.lineStrong, lineWidth: 1))
            }

            // Headers
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("HEADERS")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.text3)
                    Spacer()
                    Button {
                        draft.headers.append(ReplayHeaderItem(name: "", value: ""))
                    } label: {
                        Label("Add Header", systemImage: "plus")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                }

                ScrollView {
                    VStack(spacing: 6) {
                        ForEach($draft.headers) { $item in
                            HStack(spacing: 6) {
                                TextField("Header Name", text: $item.name)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 11, design: .monospaced))
                                    .padding(.horizontal, 7)
                                    .frame(width: 180, height: 24)
                                    .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 5))
                                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(theme.line, lineWidth: 1))
                                TextField("Value", text: $item.value)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 11, design: .monospaced))
                                    .padding(.horizontal, 7)
                                    .frame(height: 24)
                                    .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 5))
                                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(theme.line, lineWidth: 1))
                                Button {
                                    draft.headers.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .foregroundStyle(theme.text3)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxHeight: 130)
            }

            // Request Body
            VStack(alignment: .leading, spacing: 6) {
                Text("REQUEST BODY")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.text3)
                TextEditor(text: $draft.bodyText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(height: 110)
                    .padding(6)
                    .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line, lineWidth: 1))
            }

            // Send action row
            HStack(spacing: 10) {
                Button {
                    sendRequest()
                } label: {
                    if isSending {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Send", systemImage: "paperplane.fill")
                    }
                }
                .buttonStyle(SnifLeafPrimaryButtonStyle())
                .disabled(isSending || draft.urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if let response {
                    Button {
                        saveToLogs(response)
                    } label: {
                        Label(savedNotice ? "Saved" : "Save to Logs", systemImage: savedNotice ? "checkmark" : "square.and.arrow.down")
                    }
                    .buttonStyle(SnifLeafSecondaryButtonStyle())
                    .disabled(savedNotice)
                }

                Spacer()
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.errorText)
            }

            if let response {
                Divider()
                responseView(response)
            }
        }
        .padding(20)
        .frame(width: 660, height: response == nil ? 520 : 700)
        .background(theme.bgRaised)
    }

    private func responseView(_ res: ReplayResponseResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("RESPONSE")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.text3)
                Text("\(res.statusCode)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.statusColor(res.statusCode))
                Text(String(format: "%.0f ms", res.latency * 1000))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.text2)
                Text(ByteCountFormatter.string(fromByteCount: Int64(res.responseSize), countStyle: .file))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.text2)
                Spacer()
            }

            let bodyText = formattedResponseBody(res)
            ScrollView {
                Text(bodyText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.text1)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(maxHeight: 170)
            .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.line, lineWidth: 1))
        }
    }

    private func formattedResponseBody(_ res: ReplayResponseResult) -> String {
        guard !res.responseBody.isEmpty else { return "(empty response body)" }
        guard let text = String(data: res.responseBody, encoding: .utf8) else {
            return "[binary response: \(res.responseBody.count) bytes]"
        }
        return JSONPrettyPrinter.prettyPrinted(text) ?? text
    }

    private func sendRequest() {
        isSending = true
        errorMessage = nil
        savedNotice = false
        let currentDraft = draft

        Task { @MainActor in
            do {
                let result = try await service.send(currentDraft)
                self.response = result
            } catch {
                self.errorMessage = error.localizedDescription
            }
            self.isSending = false
        }
    }

    private func saveToLogs(_ res: ReplayResponseResult) {
        let entry = res.toLogEntry(draft: draft)
        Task { @MainActor in
            await onSaveLog(entry)
            savedNotice = true
        }
    }
}
