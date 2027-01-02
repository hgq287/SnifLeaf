//
//  TitleBarViews.swift
//  SnifLeaf-macOS
//
//  Title bar pieces: the current screen title with a short subtitle,
//  and the capture control capsule that starts or stops the proxy.
//

import SwiftUI
import Shared
import SnifLeafDomain

/// The address mitmdump listens on. MitmProcessManager uses the same values.
enum ProxyAddress {
    static let display = "127.0.0.1:8080"
}

private func requestCountText(_ count: Int) -> String {
    count == 1 ? "1 request" : "\(count.formatted()) requests"
}

// MARK: - Screen title

struct SceneTitleView: View {
    let tab: SidebarTab
    @ObservedObject var logList: LogListInteractor
    @ObservedObject var proxy: MitmProcessManager
    @EnvironmentObject private var appState: AppState

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(tab.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.text1)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(theme.text3)
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        switch tab {
        case .liveLogs:
            let total = logList.totalLogsCount
            let isSearching = !logList.searchText.isEmpty || !logList.chipFilter.isEmpty
            switch (logList.hostFilter, isSearching) {
            case (let host?, true):
                return "\(total.formatted()) matching from \(host)"
            case (let host?, false):
                return "\(requestCountText(total)) from \(host)"
            case (nil, true):
                return "\(requestCountText(total)) matching"
            case (nil, false):
                return requestCountText(total)
            }
        case .appCapture:
            return "Scoped CLI sessions and per-app local capture"
        case .captureStatus:
            return "Live state, local storage, and privacy"
        case .secrets:
            return "Secret masking and findings"
        case .agentMonitor:
            return "Per-agent hosts, allowed lists, and heuristic secret warnings"
        case .benchmarks:
            return "Latency and errors by \(appState.selectedDimension.rawValue.lowercased())"
        case .anomalies:
            return "Unusual requests in recent traffic"
        case .proxyControl:
            return proxy.isProxyRunning ? "Running on \(proxy.listenAddressDisplay)" : proxy.state.label
        case .settings:
            return "Appearance, privacy, rules, and about"
        }
    }
}

// MARK: - Capture control

/// Start or stop the proxy and see its state at a glance.
/// It does the same as the button on the Proxy Control screen.
struct CaptureControl: View {
    @ObservedObject var proxy: MitmProcessManager
    @ObservedObject var traffic: TrafficSummaryInteractor

    @Environment(\.theme) private var theme
    @State private var isStarting = false
    @State private var startError: String?
    @State private var isToggleHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: toggleProxy) {
                Image(systemName: proxy.isProxyRunning ? "stop.fill" : "record.circle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(proxy.isProxyRunning ? theme.danger : theme.accent)
                    .frame(width: 32, height: 28)
                    .background(isToggleHovered ? theme.bgBtnHover : Color.clear)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isToggleHovered = $0 }
            .disabled(isStarting)
            .help(proxy.isProxyRunning ? "Stop Proxy" : "Start Proxy")
            .accessibilityLabel(proxy.isProxyRunning ? "Stop Proxy" : "Start Proxy")

            Rectangle()
                .fill(theme.lineStrong)
                .frame(width: 1)

            HStack(spacing: 10) {
                ZStack {
                    if proxy.isProxyRunning {
                        Circle()
                            .fill(theme.accent.opacity(0.28))
                            .frame(width: 13, height: 13)
                    }
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                }

                Text(statusText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.text1)

                separator

                Text(proxy.listenAddressDisplay)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(theme.text2)

                separator

                Text(requestCountText(traffic.summary.totalCount))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(theme.text2)
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(theme.bgRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(theme.lineStrong, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .fixedSize()
        .help((startError ?? proxy.lastError).map { "Proxy error: \($0)" } ?? "")
    }

    private var statusDotColor: Color {
        if case .failed = proxy.state { return theme.danger }
        if isStarting || proxy.state == .starting { return theme.warn }
        return proxy.isProxyRunning ? theme.accent : theme.text4
    }

    private var statusText: String {
        if isStarting || proxy.state == .starting { return "Starting" }
        if case .failed = proxy.state { return "Proxy error" }
        return proxy.isProxyRunning ? "Recording" : "Proxy stopped"
    }

    private var separator: some View {
        Rectangle()
            .fill(theme.lineStrong)
            .frame(width: 1, height: 12)
    }

    private func toggleProxy() {
        if proxy.isProxyRunning {
            proxy.stopProxy()
            return
        }
        isStarting = true
        startError = nil
        Task {
            do {
                try await proxy.startProxy()
            } catch {
                print("CaptureControl: Failed to start proxy: \(error)")
                startError = error.localizedDescription
            }
            isStarting = false
        }
    }
}
