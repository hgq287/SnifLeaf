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
    // Kept for the life of the window, so the proxy console still has its lines after
    // the user visits other screens.
    @StateObject private var proxyConsole = ProxyConsoleRecorder()
    // The same saved value LogListView reads, so the button and the screen always agree.
    @AppStorage(InspectorStorageKey.hidden) private var isInspectorHidden = false

    var body: some View {
        VStack(spacing: 0) {
            NavigationView {
                SidebarView(
                    selection: $selectedTab,
                    logList: appState.logListInteractor,
                    anomalies: appState.amomaliesInteractor,
                    traffic: appState.trafficSummaryInteractor
                )
                .frame(minWidth: 200)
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

            // Spans the full window width, under both the sidebar and the content.
            StatusBarView(traffic: appState.trafficSummaryInteractor)
        }
        // The title bar shows its own screen title and subtitle instead of the window title.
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

            // Only Live Logs has an inspector, so the button shows only there.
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
        .onAppear {
            // Listen before startup, so the first lines from mitmdump are not missed.
            proxyConsole.attach(to: appState.proxyManager)
            // Initialize the app state and start necessary processes
            appState.startup()
        }
        .onDisappear() {
            // Clean up resources if needed
            appState.shutdown()
        }
    }

    @ViewBuilder
    private func destinationView(for tab: SidebarTab) -> some View {
        switch tab {
        case .liveLogs:
            LogListView()
                .environmentObject(appState.logListInteractor)
        case .benchmarks:
            BenchmarkView()
                .tabItem { Label("Benchmarks", systemImage: "chart.bar.fill") }
        case .anomalies:
            AnomalyView()
                .environmentObject(appState.amomaliesInteractor)
        case .proxyControl:
            ProxyControlView()
                .environmentObject(appState.proxyManager)
                .environmentObject(proxyConsole)
        case .settings:
            SettingsView()
        }
    }

    private func toggleSidebar() {
        #if os(macOS)
        NSApp.keyWindow?.firstResponder?.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
        #endif
    }
}

// MARK: - Preview Provider
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(AppState())
            .appTheme()
    }
}
