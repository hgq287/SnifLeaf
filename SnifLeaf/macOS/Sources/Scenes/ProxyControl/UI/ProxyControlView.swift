//
//  ProxyControlView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 12/6/25.
//
//  Starts and stops mitmproxy, shows its recent output, and explains the system
//  settings SnifLeaf cannot change by itself.
//

import SwiftUI
import AppKit
import Shared

struct ProxyControlView: View {
    var onOpenAppCapture: (() -> Void)? = nil

    @EnvironmentObject var mitmProcessManager: MitmProcessManager
    @EnvironmentObject var console: ProxyConsoleRecorder
    @Environment(\.theme) private var theme

    /// The width of the page content, measured so the layout can pick one or two columns.
    @State private var contentWidth: CGFloat = 0

    /// Below this width the cards stack in one column.
    private static let twoColumnMinWidth: CGFloat = 860
    private static let columnSpacing: CGFloat = 16

    var body: some View {
        PageContainer {
            systemProxyNoticeBanner
            Group {
                if contentWidth >= Self.twoColumnMinWidth {
                    // The left column is a little wider, like the design: 1.15 to 1.
                    let leftWidth = ((contentWidth - Self.columnSpacing) * 1.15 / 2.15).rounded(.down)
                    HStack(alignment: .top, spacing: Self.columnSpacing) {
                        VStack(spacing: 16) {
                            statusCard
                            consoleCard
                        }
                        .frame(width: leftWidth)
                        setupCard
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    VStack(spacing: 16) {
                        statusCard
                        setupCard
                        consoleCard
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
        }
        .navigationTitle("Proxy Control")
    }

    private var isRunning: Bool {
        #if DEBUG
        if DebugProxyPreview.isEnabled { return true }
        #endif
        return mitmProcessManager.isProxyRunning
    }

    private var consoleLines: [ProxyConsoleLine] {
        #if DEBUG
        if DebugProxyPreview.isEnabled { return DebugProxyPreview.sampleLog().lines }
        #endif
        return console.log.lines
    }

    private var systemProxyNoticeBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "info.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.info)
            VStack(alignment: .leading, spacing: 2) {
                Text("System proxy is left under your control")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Text("Starting the proxy listens on \(mitmProcessManager.listenAddressDisplay) without changing macOS Network settings. Point your browser or system proxy there, or use App Capture for scoped CLI and per-app capture.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if let onOpenAppCapture {
                    Button("App Capture", action: onOpenAppCapture)
                        .buttonStyle(SnifLeafSecondaryButtonStyle(compact: true))
                }
                Button("Network Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(SnifLeafSecondaryButtonStyle(compact: true))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(theme.info.opacity(theme.isDark ? 0.10 : 0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.info.opacity(0.28), lineWidth: 1))
    }

    private var statusCard: some View {
        ProxyStatusCard(
            isRunning: isRunning,
            address: mitmProcessManager.listenAddressDisplay,
            engine: "mitmproxy",
            toggle: toggleProxy
        )
    }

    private var consoleCard: some View {
        ProxyConsoleCard(lines: consoleLines)
    }

    private var setupCard: some View {
        ProxySetupCard(steps: Self.setupSteps, note: Self.setupNote)
    }

    private func toggleProxy() {
        #if DEBUG
        // The running look is only drawn, so there is nothing to start or stop.
        if DebugProxyPreview.isEnabled { return }
        #endif
        if mitmProcessManager.isProxyRunning {
            mitmProcessManager.stopProxy()
        } else {
            Task {
                do {
                    try await mitmProcessManager.startProxy()
                } catch {
                    print("Error starting proxy: \(error)")
                }
            }
        }
    }

    static let setupSteps: [ProxySetupCard.Step] = [
        .init(
            number: 1,
            title: "mitmproxy is included",
            text: "SnifLeaf already includes mitmproxy. You do not need to install it separately."
        ),
        .init(
            number: 2,
            title: "Configure System Proxy",
            text: "Open System Settings, then Network, choose your Wi-Fi or Ethernet, click Details, then Proxies. Turn on Web Proxy (HTTP) and Secure Web Proxy (HTTPS). Set the server to `127.0.0.1` and the port to `8080`, then click OK."
        ),
        .init(
            number: 3,
            title: "Install SSL Certificate",
            text: "While the proxy is running, open `http://mitm.it` in your browser. Download `mitmproxy-ca-cert.pem`, add it to Keychain Access, and set it to Always Trust."
        ),
    ]

    static let setupNote = "SnifLeaf stores its mitmproxy certificate in Application Support/SnifLeaf/mitmproxy and leaves your system proxy settings under your control."
}

// MARK: - Preview
#if DEBUG
struct ProxyControlView_Previews: PreviewProvider {
    static var previews: some View {
        ProxyControlView()
            .environmentObject(PreviewHelpers.makeMitmProcessManager())
            .environmentObject(ProxyConsoleRecorder())
            .previewDisplayName("Proxy Control View")
    }
}
#endif
