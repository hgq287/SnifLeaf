//
//  LogFilterChipsView.swift
//  SnifLeaf-macOS
//
//  Method and status chips for the log list, plus a chip for the host filter
//  set from the sidebar.
//

import SwiftUI
import SnifLeafDomain

/// Clicking a chip turns it on or off. Several chips in one group can be on at once and
/// mean "any of these". "All" turns off every chip in its group.
struct LogFilterChipsView: View {
    @ObservedObject var logListInteractor: LogListInteractor

    @Environment(\.theme) private var theme

    private var filter: LogQueryFilter { logListInteractor.chipFilter }

    var body: some View {
        HStack(spacing: 14) {
            group("Method") {
                FilterChip(title: "All", isOn: filter.methods.isEmpty) {
                    logListInteractor.chipFilter.methods = []
                }
                ForEach(LogMethodFilter.allCases, id: \.self) { method in
                    FilterChip(
                        title: method.title,
                        isOn: filter.methods.contains(method),
                        titleColor: theme.methodColor(method == .other ? "" : method.rawValue),
                        monospaced: method != .other,
                        accessibilityName: method == .other ? "Other methods" : "\(method.rawValue) requests"
                    ) {
                        logListInteractor.chipFilter.toggle(method)
                    }
                }
            }

            group("Status") {
                FilterChip(title: "All", isOn: filter.statusClasses.isEmpty) {
                    logListInteractor.chipFilter.statusClasses = []
                }
                ForEach(LogStatusClass.allCases, id: \.self) { statusClass in
                    FilterChip(
                        title: statusClass.title,
                        isOn: filter.statusClasses.contains(statusClass),
                        swatch: theme.statusColor(statusClass.codes.lowerBound),
                        accessibilityName: "Status \(statusClass.title)"
                    ) {
                        logListInteractor.chipFilter.toggle(statusClass)
                    }
                }
            }

            FilterChip(
                title: "Secrets",
                isOn: filter.hasSecrets,
                swatch: theme.errorText,
                accessibilityName: "Secret findings"
            ) {
                logListInteractor.chipFilter.hasSecrets.toggle()
            }

            if let appName = filter.normalizedProcessName {
                AppFilterChip(appName: appName) {
                    logListInteractor.setProcessFilter(nil)
                }
            }

            if let host = logListInteractor.hostFilter {
                HostFilterChip(host: host) {
                    logListInteractor.setHostFilter(nil)
                }
            }
        }
    }

    private func group<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(theme.text3)
                .padding(.trailing, 2)
                .accessibilityHidden(true)
            content()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(label) filter")
    }
}

/// One pill shaped toggle, in the style of the design's .chip.
struct FilterChip: View {
    let title: String
    let isOn: Bool
    var titleColor: Color? = nil
    var monospaced = false
    var swatch: Color? = nil
    var accessibilityName: String? = nil
    let action: () -> Void

    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let swatch {
                    Circle()
                        .fill(swatch)
                        .frame(width: 6, height: 6)
                }
                Text(title)
                    .font(monospaced
                          ? .system(size: 10.5, weight: .bold, design: .monospaced)
                          : .system(size: 11, weight: .medium))
                    .foregroundStyle(textColor)
            }
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(isOn ? theme.bgRaised2 : Color.clear, in: Capsule())
            .overlay(
                Capsule().strokeBorder(isOn || isHovered ? theme.lineStrong : theme.line, lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(accessibilityName ?? title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // An off chip is dimmed. A method chip keeps its method color when it is on.
    private var textColor: Color {
        guard isOn else { return isHovered ? theme.text1 : theme.text2 }
        return titleColor ?? theme.text1
    }
}

/// The host picked in the sidebar, shown as a chip that removes the filter when clicked.
private struct HostFilterChip: View {
    let host: String
    let onRemove: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: onRemove) {
            HStack(spacing: 5) {
                Image(systemName: "globe")
                // A long host is cut in the middle, so its start and its domain both stay readable.
                Text(host)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 200)
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(theme.text1)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(theme.bgRaised2, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.lineStrong, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // Takes only the room it needs, instead of stretching across the free space.
        .fixedSize()
        .help("Remove host filter")
        .accessibilityLabel("Host filter \(host)")
        .accessibilityHint("Removes the host filter")
    }
}

/// Removable pill for the active source app filter.
private struct AppFilterChip: View {
    let appName: String
    let onClear: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: onClear) {
            HStack(spacing: 5) {
                Image(systemName: "app.badge")
                    .font(.system(size: 10))
                Text(appName)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(theme.accentText)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(theme.bgRaised2, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.accent.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("Clear source app filter")
        .accessibilityLabel("Source app filter \(appName), click to clear")
    }
}
