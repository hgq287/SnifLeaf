//
//  SidebarView.swift
//  SnifLeaf-macOS
//
//  The app sidebar following the v4 token design: screens grouped into Capture,
//  Watch, Analyze and Proxy, with dynamic Hosts and Apps quick filters, and
//  Settings plus the engine note pinned to the bottom.
//

import SwiftUI
import SnifLeafDomain

/// The screens shown in the sidebar.
enum SidebarTab: String, CaseIterable, Identifiable {
    case liveLogs = "Live Logs"
    case appCapture = "App Capture"
    case captureStatus = "Capture Status"
    case agentMonitor = "Agent Monitor"
    case secrets = "Secrets"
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
        case .secrets: return "key"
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
        case .agentMonitor, .secrets: return .watch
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
    @ObservedObject var secrets: SecretsInteractor

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(SidebarSection.allCases.enumerated()), id: \.element.id) { index, section in
                        sectionHeader(section.rawValue, topPadding: index == 0 ? 8 : 14)

                        ForEach(section.tabs) { tab in
                            SidebarNavRow(
                                title: tab.title,
                                systemImage: tab.systemImage,
                                isSelected: selection == tab,
                                badge: badge(for: tab)
                            ) {
                                selection = tab
                            }
                        }
                    }

                    if !traffic.topHosts.isEmpty {
                        sectionHeader("Hosts", topPadding: 14)
                        ForEach(traffic.topHosts) { item in
                            hostRow(item)
                        }
                    }

                    if !traffic.topProcesses.isEmpty {
                        sectionHeader("Apps", topPadding: 14)
                        ForEach(traffic.topProcesses) { item in
                            processRow(item)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }

            footer
        }
        .background(theme.bgSidebar)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(theme.line)
                .frame(width: 1)
        }
    }

    private func sectionHeader(_ title: String, topPadding: CGFloat) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(theme.text3)
            .padding(.horizontal, 8)
            .padding(.top, topPadding)
            .padding(.bottom, 4)
    }

    private func badge(for tab: SidebarTab) -> SidebarRowBadge? {
        switch tab {
        case .liveLogs where traffic.summary.totalCount > 0:
            return .count(traffic.summary.totalCount)
        case .secrets where secrets.totalFindingsCount > 0:
            return .alertCount(secrets.totalFindingsCount)
        case .anomalies where !anomalies.anomalies.isEmpty:
            return .alertCount(anomalies.anomalies.count)
        default:
            return nil
        }
    }

    private func processRow(_ item: ProcessLogCount) -> some View {
        let isActive = selection == .liveLogs
            && logList.chipFilter.normalizedProcessName?.caseInsensitiveCompare(item.processName) == .orderedSame
        return SidebarFilterRow(
            title: item.processName,
            systemImage: "app.dashed",
            count: item.count,
            isActive: isActive,
            helpText: "Show only requests from \(item.processName)"
        ) {
            if isActive {
                logList.setProcessFilter(nil)
            } else {
                logList.setProcessFilter(item.processName)
                selection = .liveLogs
            }
        }
    }

    private func hostRow(_ item: HostLogCount) -> some View {
        let isActive = selection == .liveLogs
            && logList.hostFilter?.caseInsensitiveCompare(item.host) == .orderedSame
        return SidebarFilterRow(
            title: item.host,
            systemImage: "globe",
            count: item.count,
            isActive: isActive,
            helpText: "Show only \(item.host)"
        ) {
            if isActive {
                logList.setHostFilter(nil)
            } else {
                logList.setHostFilter(item.host)
                selection = .liveLogs
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle()
                .fill(theme.line)
                .frame(height: 1)

            SidebarNavRow(
                title: SidebarTab.settings.title,
                systemImage: SidebarTab.settings.systemImage,
                isSelected: selection == .settings,
                badge: nil
            ) {
                selection = .settings
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)

            HStack(spacing: 6) {
                Image(systemName: "cpu")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.text4)
                Text("mitmproxy engine, bundled")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
                    .lineLimit(1)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
        }
        .background(theme.bgSidebar)
    }
}

private enum SidebarRowBadge {
    case count(Int)
    case alertCount(Int)
}

private struct SidebarNavRow: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let badge: SidebarRowBadge?
    let action: () -> Void

    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? theme.accent : theme.text3)
                    .frame(width: 18, alignment: .center)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? theme.text1 : theme.text2)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let badge {
                    badgeView(badge)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? theme.navActive : (isHovered ? theme.bgHover : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isSelected ? theme.line : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func badgeView(_ badge: SidebarRowBadge) -> some View {
        switch badge {
        case .count(let n):
            Text(n.formatted())
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(theme.text3)
        case .alertCount(let n):
            HStack(spacing: 4) {
                Circle()
                    .fill(theme.danger)
                    .frame(width: 6, height: 6)
                Text(n.formatted())
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.text2)
            }
        }
    }
}

private struct SidebarFilterRow: View {
    let title: String
    let systemImage: String
    let count: Int
    let isActive: Bool
    let helpText: String
    let action: () -> Void

    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(isActive ? theme.accent : theme.text3)
                    .frame(width: 18, alignment: .center)

                Text(title)
                    .font(.system(size: 12, weight: isActive ? .medium : .regular))
                    .foregroundStyle(isActive ? theme.text1 : theme.text2)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)

                Text(count.formatted())
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(isActive ? theme.accentText : theme.text3)
            }
            .padding(.horizontal, 8)
            .frame(height: 25)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isActive ? theme.bgSelected : (isHovered ? theme.bgHover : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
