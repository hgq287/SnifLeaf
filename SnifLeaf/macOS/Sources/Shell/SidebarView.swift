//
//  SidebarView.swift
//  SnifLeaf-macOS
//
//  The app sidebar: screens grouped into Capture, Watch, Analyze and Proxy,
//  with Settings and the engine note pinned to the bottom.
//

import SwiftUI
import SnifLeafDomain

/// The screens shown in the sidebar.
enum SidebarTab: String, CaseIterable, Identifiable {
    case liveLogs = "Live Logs"
    case appCapture = "App Capture"
    case captureStatus = "Capture Status"
    case agentMonitor = "Agent Monitor"
    case benchmarks = "Benchmarks"
    case anomalies = "AI Anomaly Detection"
    case proxyControl = "Proxy Control"
    case settings = "Settings"

    var id: String { rawValue }

    var title: String { rawValue }

    var systemImage: String {
        switch self {
        case .liveLogs: return "waveform.path.ecg"
        case .appCapture: return "app.badge.checkmark"
        case .captureStatus: return "eye"
        case .agentMonitor: return "shield.lefthalf.filled"
        case .benchmarks: return "chart.bar"
        case .anomalies: return "exclamationmark.triangle"
        case .proxyControl: return "checkmark.shield"
        case .settings: return "gearshape"
        }
    }

    /// The sidebar group for this screen. Settings has no group because
    /// it sits at the bottom of the sidebar.
    var section: SidebarSection? {
        switch self {
        case .liveLogs, .appCapture, .captureStatus: return .capture
        case .agentMonitor: return .watch
        case .benchmarks, .anomalies: return .analyze
        case .proxyControl: return .proxy
        case .settings: return nil
        }
    }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case capture = "Capture"
    case watch = "Watch"
    case analyze = "Analyze"
    case proxy = "Proxy"

    var id: String { rawValue }

    var tabs: [SidebarTab] {
        SidebarTab.allCases.filter { $0.section == self }
    }
}

struct SidebarView: View {
    @Binding var selection: SidebarTab
    @ObservedObject var logList: LogListInteractor
    @ObservedObject var anomalies: AnomaliesInteractor
    @ObservedObject var traffic: TrafficSummaryInteractor

    @Environment(\.theme) private var theme

    var body: some View {
        List(selection: listSelection) {
            ForEach(SidebarSection.allCases) { section in
                Section {
                    ForEach(section.tabs) { tab in
                        row(for: tab)
                            .tag(tab)
                    }
                } header: {
                    Text(section.rawValue)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.text3)
                }
            }

            if !traffic.topProcesses.isEmpty {
                appsSection
            }

            if !traffic.topHosts.isEmpty {
                hostsSection
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(theme.bgSidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footer
        }
    }

    /// The list only selects grouped screens. Settings is selected from the footer,
    /// so the list shows no selection while Settings is open.
    private var listSelection: Binding<SidebarTab?> {
        Binding(
            get: { selection.section == nil ? nil : selection },
            set: { newValue in
                if let newValue { selection = newValue }
            }
        )
    }

    private func row(for tab: SidebarTab) -> some View {
        HStack(spacing: 8) {
            Label(tab.title, systemImage: tab.systemImage)
                .foregroundStyle(theme.text1)
            Spacer(minLength: 4)
            countBadge(for: tab)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func countBadge(for tab: SidebarTab) -> some View {
        switch tab {
        case .liveLogs where traffic.summary.totalCount > 0:
            // All stored requests, counted in the database, not only the loaded page.
            Text(traffic.summary.totalCount.formatted())
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(theme.text3)
        case .anomalies where !anomalies.anomalies.isEmpty:
            HStack(spacing: 4) {
                Circle()
                    .fill(theme.danger)
                    .frame(width: 6, height: 6)
                Text(anomalies.anomalies.count.formatted())
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(theme.danger)
            }
        default:
            EmptyView()
        }
    }

    // MARK: Apps

    private var appsSection: some View {
        Section {
            ForEach(traffic.topProcesses) { item in
                appRow(item)
            }
        } header: {
            HStack {
                Text("Apps")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.text3)
                Spacer()
                if logList.chipFilter.normalizedProcessName != nil {
                    Button("Show All") {
                        logList.setProcessFilter(nil)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.accentText)
                }
            }
        }
    }

    private func appRow(_ item: ProcessLogCount) -> some View {
        let isActive = logList.chipFilter.normalizedProcessName?.caseInsensitiveCompare(item.processName) == .orderedSame

        return Button {
            selection = .liveLogs
            logList.setProcessFilter(isActive ? nil : item.processName)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "app.badge")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
                Text(item.processName)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text1)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(item.count.formatted())
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(theme.text3)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isActive ? theme.bgSelected : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show only \(item.processName)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: - Hosts

    /// The busiest hosts over all stored logs. Clicking one shows only its logs
    /// in Live Logs. Clicking it again, or Show All, clears the filter.
    private var hostsSection: some View {
        Section {
            ForEach(traffic.topHosts) { item in
                hostRow(item)
            }
        } header: {
            HStack {
                Text("Hosts")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.text3)
                Spacer()
                if logList.hostFilter != nil {
                    Button("Show All") {
                        logList.setHostFilter(nil)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.accentText)
                }
            }
        }
    }

    private func hostRow(_ item: HostLogCount) -> some View {
        let isActive = logList.hostFilter == item.host

        return Button {
            selection = .liveLogs
            logList.setHostFilter(isActive ? nil : item.host)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
                Text(item.host)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text1)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(item.count.formatted())
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(theme.text3)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isActive ? theme.bgSelected : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show only \(item.host)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle()
                .fill(theme.line)
                .frame(height: 1)

            Button {
                selection = .settings
            } label: {
                Label(SidebarTab.settings.title, systemImage: SidebarTab.settings.systemImage)
                    .foregroundStyle(theme.text1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(selection == .settings ? theme.navActive : Color.clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)

            Label("mitmproxy engine, bundled", systemImage: "cpu")
                .font(.system(size: 11))
                .foregroundStyle(theme.text3)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
        }
        .background(theme.bgSidebar)
    }
}
