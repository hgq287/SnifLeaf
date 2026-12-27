//
//  AgentMonitorView.swift
//  SnifLeaf-macOS
//
//  AI Agent Monitor: warnings, per-agent cards, allowed host management,
//  and a clear note that alerts are heuristic.
//

import SwiftUI
import SnifLeafDomain
import SnifLeafApplication

struct AgentMonitorView: View {
    @ObservedObject var interactor: AgentMonitorInteractor
    let onInspectLog: (Int64) -> Void
    var onShowApp: (String) -> Void = { _ in }

    @State private var newAllowedHost: [String: String] = [:]
    @Environment(\.theme) private var theme

    var body: some View {
        PageContainer {
            VStack(alignment: .leading, spacing: 18) {
                header
                warningsCard
                agentGrid
                disclaimer
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear {
            interactor.refresh()
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(theme.accentText)
                .frame(width: 40, height: 40)
                .background(theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text("What your AI agents send")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Text("Claude Code, Codex, and Cursor: where they connect, how much they send, and whether a secret went somewhere new.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button {
                interactor.refresh()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(interactor.isLoading)
        }
    }

    private var warningsCard: some View {
        PageCard(title: "Warnings", count: interactor.report.alerts.count) {
            if interactor.report.alerts.isEmpty {
                Text("No secret findings or large uploads to unknown hosts in the recent logs.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text3)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(interactor.report.alerts.prefix(50).enumerated()), id: \.element.id) { index, alert in
                        warningRow(alert)
                        if index < min(interactor.report.alerts.count, 50) - 1 {
                            Rectangle().fill(theme.line).frame(height: 1).padding(.leading, 48)
                        }
                    }
                }
            }
        }
    }

    private func warningRow(_ alert: AgentAlert) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: alert.kind == .largeUploadToUnknownHost ? "arrow.up.circle.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 14))
                .foregroundStyle(alert.kind.severity == .high ? theme.errorText : theme.warn)
                .frame(width: 28, height: 28)
                .background(
                    (alert.kind.severity == .high ? theme.errorText : theme.warn).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 7)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text("\(alert.kind.title): \(alert.appName) to \(alert.host)")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.text1)
                    .lineLimit(1)
                Text("\(alert.method.uppercased()) \(alert.path)  \(alert.detail)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.text2)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(alert.timestamp, style: .time)
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.text3)
            if let logID = alert.logID {
                Button("Inspect") {
                    onInspectLog(logID)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var agentGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
            ForEach(interactor.report.summaries) { summary in
                agentCard(summary)
            }
        }
    }

    private func agentCard(_ summary: AgentTrafficSummary) -> some View {
        PageCard(title: summary.appName, trailing: {
            Button("Show requests") {
                onShowApp(summary.appName)
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(theme.accentText)
        }) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    metric("Requests", "\(summary.requestCount)", tone: theme.text1)
                    metric("Hosts", "\(summary.hosts.count)", tone: theme.text1)
                    metric("Sent", ByteCountFormatter.string(fromByteCount: Int64(summary.bytesSent), countStyle: .file), tone: theme.text1)
                    metric("Secrets", "\(summary.secretFindingsCount)", tone: summary.secretFindingsCount > 0 ? theme.warn : theme.text1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 12)

                Rectangle().fill(theme.line).frame(height: 1)

                Text("HOSTS CONTACTED")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(theme.text3)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 4)

                if summary.hosts.isEmpty {
                    Text("No captured traffic for \(summary.appName) yet.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text3)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                } else {
                    ForEach(summary.hosts) { stat in
                        hostRow(stat, summary: summary)
                    }
                }

                if summary.isTrackedAgent {
                    HStack(spacing: 8) {
                        TextField("Add allowed host", text: hostBinding(summary.appName))
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, design: .monospaced))
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.lineStrong, lineWidth: 1))
                        Button("Add") {
                            let host = (newAllowedHost[summary.appName] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !host.isEmpty else { return }
                            interactor.allowHost(host, for: summary.appName)
                            newAllowedHost[summary.appName] = ""
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled((newAllowedHost[summary.appName] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    private func hostBinding(_ app: String) -> Binding<String> {
        Binding(
            get: { newAllowedHost[app] ?? "" },
            set: { newAllowedHost[app] = $0 }
        )
    }

    private func metric(_ label: String, _ value: String, tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 18, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tone)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(theme.text3)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hostRow(_ stat: AgentHostStat, summary: AgentTrafficSummary) -> some View {
        HStack(spacing: 8) {
            Text(stat.host)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(theme.text1)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            Text("\(stat.requestCount)")
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.text3)
            if summary.isTrackedAgent {
                if stat.isAllowed {
                    statusPill("Allowed", color: theme.ok)
                    Button("Remove") {
                        interactor.removeAllowedHost(stat.host, for: summary.appName)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
                } else {
                    statusPill("New host", color: theme.warn)
                    Button("Allow") {
                        interactor.allowHost(stat.host, for: summary.appName)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private func statusPill(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(color.opacity(0.12), in: Capsule())
    }

    private var disclaimer: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .foregroundStyle(theme.warn)
                .padding(.top, 1)
            Text("These are warnings based on the traffic SnifLeaf captured. They can miss things and they can be wrong. SnifLeaf does not detect spyware or prove that an app is safe.")
                .font(.system(size: 11.5))
                .foregroundStyle(theme.text2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(theme.warn.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.warn.opacity(0.28), lineWidth: 1))
    }
}
