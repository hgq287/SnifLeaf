//
//  ContentView.swift
//  SnifLeaf
//
//  Created by Hg Q. on 20/4/25.
//

import SwiftUI
import SnifLeafCore

struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.theme) private var theme

    @State private var selectedTab: SidebarTab = .liveLogs
    @StateObject private var proxyConsole = ProxyConsoleRecorder()
    @AppStorage(InspectorStorageKey.hidden) private var isInspectorHidden = false

    var body: some View {
        VStack(spacing: 0) {
            if let dbError = appState.databaseError {
                databaseErrorBanner(dbError)
            }

            NavigationView {
                SidebarView(
                    selection: $selectedTab,
                    logList: appState.logListInteractor,
                    anomalies: appState.amomaliesInteractor,
                    traffic: appState.trafficSummaryInteractor,
                    secrets: appState.secretsInteractor
                )
                .frame(minWidth: 224, idealWidth: 224, maxWidth: 260)
                .navigationTitle("SnifLeaf")
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Button(action: toggleSidebar) {
                            Image(systemName: "sidebar.leading")
                        }
                    }
                }

                destinationView(for: selectedTab)
            }

            StatusBarView(traffic: appState.trafficSummaryInteractor)
        }
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                SceneTitleView(
                    tab: selectedTab,
                    logList: appState.logListInteractor,
                    proxy: appState.proxyManager
                )
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarItem(placement: .principal) {
                CaptureControl(
                    proxy: appState.proxyManager,
                    traffic: appState.trafficSummaryInteractor
                )
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarItem(placement: .primaryAction) {
                AppearanceMenu()
            }

            if selectedTab == .liveLogs {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isInspectorHidden.toggle()
                    } label: {
                        Image(systemName: "sidebar.trailing")
                    }
                    .help(isInspectorHidden ? "Show Inspector (Command-I)" : "Hide Inspector (Command-I)")
                    .accessibilityLabel(isInspectorHidden ? "Show Inspector" : "Hide Inspector")
                }
            }
        }
        .toolbarBackground(theme.bgWindow, for: .windowToolbar)
        .tint(theme.accent)
        .onAppear {
            proxyConsole.attach(to: appState.proxyManager)
            appState.startup()
        }
        .onDisappear {
            appState.shutdown()
        }
    }

    private func databaseErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(theme.errorText)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(theme.text1)
                .lineLimit(2)
            Spacer()
            Button("Details") {
                selectedTab = .captureStatus
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(theme.errorText.opacity(0.12))
        .overlay(alignment: .bottom) { Rectangle().fill(theme.errorText.opacity(0.35)).frame(height: 1) }
    }

    @ViewBuilder
    private func destinationView(for tab: SidebarTab) -> some View {
        switch tab {
        case .liveLogs:
            LogListView(
                onOpenAppCapture: { selectedTab = .appCapture },
                onOpenProxyControl: { selectedTab = .proxyControl }
            )
                .environmentObject(appState.logListInteractor)
        case .appCapture:
            AppCaptureView()
                .environmentObject(appState)
                .environmentObject(appState.proxyManager)
        case .captureStatus:
            CaptureStatusView(
                onOpenProxyControl: { selectedTab = .proxyControl },
                onOpenAppCapture: { selectedTab = .appCapture }
            )
                .environmentObject(appState)
                .environmentObject(appState.proxyManager)
                .environmentObject(appState.logProcessor)
                .environmentObject(appState.trafficSummaryInteractor)
        case .agentMonitor:
            AgentMonitorView(
                interactor: appState.agentMonitorInteractor,
                onInspectLog: { logID in
                    selectedTab = .liveLogs
                    appState.logListInteractor.focusedLogID = logID
                },
                onShowApp: { appName in
                    appState.logListInteractor.setProcessFilter(appName)
                    selectedTab = .liveLogs
                }
            )
        case .secrets:
            SecretsView(
                interactor: appState.secretsInteractor,
                onInspectLog: { logID in
                    selectedTab = .liveLogs
                    appState.logListInteractor.focusedLogID = logID
                }
            )
        case .benchmarks:
            BenchmarkView(
                onOpenAppCapture: { selectedTab = .appCapture },
                onOpenProxyControl: { selectedTab = .proxyControl }
            )
        case .anomalies:
            AnomalyView()
                .environmentObject(appState.amomaliesInteractor)
        case .proxyControl:
            ProxyControlView(onOpenAppCapture: { selectedTab = .appCapture })
                .environmentObject(appState.proxyManager)
                .environmentObject(proxyConsole)
        case .settings:
            SettingsView()
                .environmentObject(appState)
        }
    }

    private func toggleSidebar() {
        #if os(macOS)
        NSApp.keyWindow?.firstResponder?.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
        #endif
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(AppState())
            .appTheme()
    }
}
