//
//  CaptureStatusView.swift
//  SnifLeaf-macOS
//
//  Shows what SnifLeaf is capturing right now, where data lives on this Mac,
//  and session counters for dropped lines and failed inserts.
//

import SwiftUI
import AppKit
import Shared
import SnifLeafCore
import SnifLeafApplication

struct CaptureStatusView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var proxyManager: MitmProcessManager
    @EnvironmentObject var logProcessor: LogProcessor
    @EnvironmentObject var traffic: TrafficSummaryInteractor
    let onOpenProxyControl: () -> Void
    var onOpenAppCapture: () -> Void = {}

    @Environment(\.theme) private var theme

    var body: some View {
        PageContainer {
            VStack(alignment: .leading, spacing: 18) {
                header

                if let dbError = appState.databaseError {
                    databaseErrorCard(dbError)
                }

                HStack(alignment: .top, spacing: 16) {
                    capturingCard
                        .frame(maxWidth: .infinity)
                    storageCard
                        .frame(maxWidth: .infinity)
                }

                diagnosticsCard
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .navigationTitle("Capture Status")
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "eye")
                .font(.system(size: 20))
                .foregroundStyle(theme.accentText)
                .frame(width: 40, height: 40)
                .background(theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text("What SnifLeaf is doing")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Text("Plain facts about live capture, local storage, and privacy on this Mac.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
            }
        }
    }

    private func databaseErrorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(theme.errorText)
            VStack(alignment: .leading, spacing: 2) {
                Text("Database Startup Error")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.errorText)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text1)
                    .textSelection(.enabled)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.errorText.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.errorText.opacity(0.35), lineWidth: 1))
    }

    private var capturingCard: some View {
        ProxyPanel(title: "Capturing now", symbol: "waveform.path.ecg") {
            Text(proxyManager.state.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(proxyManager.isProxyRunning ? theme.accentText : theme.text2)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    (proxyManager.isProxyRunning ? theme.accent.opacity(0.14) : theme.bgRaised2),
                    in: Capsule()
                )
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                statusRow("State", value: proxyStateDescription)
                statusRow("Listening on", value: proxyManager.listenAddressDisplay, mono: true)
                statusRow("Process", value: processSummary)
                statusRow("Engine", value: "mitmproxy 12.1.1 (Intel x86_64, uses Rosetta 2 on Apple Silicon)")
                statusRow("Captured this session", value: "\(logProcessor.capturedCount) saved, \(proxyManager.bufferedCount) buffered")
                statusRow(
                    "Pipeline health",
                    value: "\(proxyManager.droppedLineCount) dropped JSON lines, \(logProcessor.failedInsertCount) failed inserts",
                    showsDivider: false
                )

                HStack(spacing: 8) {
                    Button("Open App Capture") {
                        onOpenAppCapture()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    Button("Open Proxy Control") {
                        onOpenProxyControl()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    private var storageCard: some View {
        ProxyPanel(title: "Stored on this Mac", symbol: "internaldrive") {
            VStack(alignment: .leading, spacing: 0) {
                statusRow(
                    "Database",
                    value: AppConfig.databaseURL.path,
                    subtitle: "\(databaseFileSizeText), \(traffic.summary.totalCount.formatted()) requests stored",
                    mono: true
                )
                statusRow(
                    "Certificate folder",
                    value: AppConfig.mitmproxyConfigURL.path,
                    subtitle: "Dedicated SnifLeaf folder, separate from ~/.mitmproxy",
                    mono: true
                )
                statusRow(
                    "Header redaction",
                    value: HeaderRedactionPolicy.isEnabledInDefaults() ? "On by default" : "Off",
                    subtitle: "Redacts Authorization, Proxy-Authorization, Cookie, and Set-Cookie before saving"
                )
                statusRow(
                    "Retention",
                    value: retentionSummary
                )
                statusRow(
                    "Sent off this Mac",
                    value: "Nothing",
                    subtitle: "All captured traffic stays in local SQLite on your Mac",
                    showsDivider: false
                )

                HStack(spacing: 8) {
                    Button("Show Data Folder in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([AppConfig.databaseURL])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    private var diagnosticsCard: some View {
        ProxyPanel(title: "Recent proxy diagnostics", symbol: "terminal") {
            VStack(alignment: .leading, spacing: 6) {
                if let err = proxyManager.lastError {
                    Text("Last error: \(err)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.errorText)
                        .textSelection(.enabled)
                }
                if let insertErr = logProcessor.lastInsertError {
                    Text("Last database write error: \(insertErr)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.errorText)
                        .textSelection(.enabled)
                }
                if proxyManager.recentStderrLines.isEmpty {
                    Text("No stderr output recorded from mitmdump yet.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text3)
                } else {
                    ForEach(Array(proxyManager.recentStderrLines.suffix(12).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(theme.text2)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func statusRow(_ label: String, value: String, subtitle: String? = nil, mono: Bool = false, showsDivider: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text3)
                    .frame(width: 126, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(value)
                        .font(mono ? .system(size: 11, design: .monospaced) : .system(size: 12))
                        .foregroundStyle(theme.text1)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if showsDivider {
                Rectangle()
                    .fill(theme.line)
                    .frame(height: 1)
                    .padding(.leading, 16)
            }
        }
    }

    private var proxyStateDescription: String {
        switch proxyManager.state {
        case .stopped: return "Stopped"
        case .starting: return "Starting mitmdump and checking port \(proxyManager.listenPort)"
        case .running: return "Running and accepting connections"
        case .stopping: return "Stopping"
        case .failed(let reason): return "Failed: \(reason)"
        }
    }

    private var activeModeSummary: String {
        switch proxyManager.captureMode {
        case .regular:
            return "Regular Proxy (--mode regular)"
        case .localApps:
            let arg = LocalCaptureSpecBuilder.modeArgument(forSpec: proxyManager.localInterceptSpec)
            return "Per-App Local Capture (--mode \(arg))"
        }
    }

    private var processSummary: String {
        guard let pid = proxyManager.processIdentifier else { return "Not running" }
        if let startedAt = proxyManager.startedAt {
            let elapsed = Int(Date().timeIntervalSince(startedAt))
            return "PID \(pid), running for \(elapsed)s"
        }
        return "PID \(pid)"
    }

    private var databaseFileSizeText: String {
        let path = AppConfig.databaseURL.path
        if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let size = attrs[.size] as? Int64 {
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
        return "Not created yet"
    }

    private var retentionSummary: String {
        let days = AppConfig.retentionMaxAgeDays
        let rows = AppConfig.retentionMaxRowCount
        return "Keep up to \(days) days and \(rows.formatted()) requests"
    }
}
