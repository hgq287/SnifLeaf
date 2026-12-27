//
//  LogListEmptyStateView.swift
//  SnifLeaf-macOS
//
//  What the Live Logs table shows when it has no rows: either nothing has been
//  captured yet, or the search and host filter match nothing.
//

import SwiftUI
import AppKit

struct LogListEmptyStateView: View {
    enum Kind {
        /// The database has no logs at all.
        case noLogs
        /// There are logs, but none match the search text or the host filter.
        case noMatches
    }

    let kind: Kind
    var isProxyRunning: Bool = false
    var listenAddress: String = ProxyAddress.display
    var onOpenAppCapture: (() -> Void)? = nil
    var onOpenProxyControl: (() -> Void)? = nil
    /// Clears the search text and the host filter. Used by the no matches state.
    let onClearFilters: () -> Void

    @Environment(\.theme) private var theme
    @State private var copiedTestCommand = false

    private var testCommand: String {
        "curl -x http://\(listenAddress) http://example.com"
    }

    var body: some View {
        VStack(spacing: 0) {
            glyph
                .padding(.bottom, 16)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.text1)
                .multilineTextAlignment(.center)
                .padding(.bottom, 6)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(theme.text2)
                .lineSpacing(4)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if kind == .noLogs && isProxyRunning {
                quickTestBox
                    .padding(.top, 16)
            }

            actions
                .padding(.top, 16)
        }
        .frame(maxWidth: 440)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bgContent)
    }

    private var quickTestBox: some View {
        HStack(spacing: 8) {
            Text(testCommand)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(theme.text1)
                .lineLimit(1)
                .textSelection(.enabled)
            Spacer(minLength: 4)
            Button(copiedTestCommand ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(testCommand, forType: .string)
                copiedTestCommand = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    copiedTestCommand = false
                }
            }
            .buttonStyle(SnifLeafSecondaryButtonStyle(compact: true))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.lineStrong, lineWidth: 1))
    }

    @ViewBuilder
    private var actions: some View {
        if kind == .noMatches {
            Button("Clear Search and Filters", action: onClearFilters)
                .buttonStyle(SnifLeafSecondaryButtonStyle())
        } else if onOpenAppCapture != nil || onOpenProxyControl != nil {
            HStack(spacing: 10) {
                if let onOpenAppCapture {
                    Button("Open App Capture", action: onOpenAppCapture)
                        .buttonStyle(SnifLeafPrimaryButtonStyle())
                }
                if let onOpenProxyControl {
                    Button(isProxyRunning ? "Proxy Setup" : "Proxy Control", action: onOpenProxyControl)
                        .buttonStyle(SnifLeafSecondaryButtonStyle())
                }
            }
        }
    }

    private var title: String {
        switch kind {
        case .noLogs:
            return isProxyRunning ? "Proxy Is Listening on \(listenAddress)" : "No Logs Captured Yet"
        case .noMatches:
            return "No Matching Logs"
        }
    }

    private var message: String {
        switch kind {
        case .noLogs:
            if isProxyRunning {
                return "SnifLeaf leaves your macOS System Proxy off by default. Launch a scoped session in App Capture, point macOS Network Proxies to \(listenAddress), or run the test command below to see requests appear live."
            }
            return "Start the proxy in the toolbar or open App Capture to inspect traffic from Claude Code, Codex, Cursor, or any macOS app."
        case .noMatches:
            return "No logs match your search or filters."
        }
    }

    private var symbolName: String {
        switch kind {
        case .noLogs: return isProxyRunning ? "dot.radiowaves.left.and.right" : "network.slash"
        case .noMatches: return "magnifyingglass"
        }
    }

    private var glyph: some View {
        ZStack {
            Circle()
                .fill(isProxyRunning && kind == .noLogs ? theme.accent.opacity(0.10) : theme.bgHover)
                .frame(width: 72, height: 72)
            Circle()
                .fill(isProxyRunning && kind == .noLogs ? theme.accent.opacity(0.18) : theme.bgRaised2)
                .frame(width: 54, height: 54)
            Image(systemName: symbolName)
                .font(.system(size: 22))
                .foregroundStyle(isProxyRunning && kind == .noLogs ? theme.accent : theme.text2)
        }
        .accessibilityHidden(true)
    }
}
