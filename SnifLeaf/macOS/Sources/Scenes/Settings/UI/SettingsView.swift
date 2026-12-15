//
//  SettingsView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 12/6/25.
//
//  The app header, the appearance choices and the About section.
//

import SwiftUI
import AppKit

struct SettingsView: View {
    @AppStorage(AppearanceStorageKey.mode) private var appearance: AppearanceMode = .defaultMode
    @AppStorage(AppearanceStorageKey.highContrast) private var highContrast = false

    private static let repositoryURL = URL(string: "https://github.com/hgq287/SnifLeaf")!

    @Environment(\.theme) private var theme

    var body: some View {
        PageContainer {
            VStack(alignment: .leading, spacing: 20) {
                appHeader

                // Notifications are not implemented yet, so there is no toggle for them.

                SettingsGroup(title: "Appearance") {
                    SettingsRow(label: "Theme") {
                        InspectorSegmented(
                            items: AppearanceMode.allCases.map { .init(option: $0, title: $0.title) },
                            selection: $appearance,
                            accessibilityLabel: "Theme"
                        )
                    }
                    SettingsRow(label: "Increase contrast", showsDivider: false) {
                        Toggle("Increase contrast", isOn: $highContrast)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                    }
                }

                SettingsGroup(title: "About SnifLeaf") {
                    SettingsRow(label: "Version") {
                        Text(AppVersionText.make(infoDictionary: Bundle.main.infoDictionary))
                            .monospacedDigit()
                            .foregroundStyle(theme.text2)
                            .textSelection(.enabled)
                    }
                    SettingsRow(showsDivider: false) {
                        Link(destination: Self.repositoryURL) {
                            HStack(spacing: 6) {
                                Text("Visit GitHub Repository")
                                Image(systemName: "arrow.up.right.square")
                                    .font(.system(size: 11))
                            }
                            .foregroundStyle(theme.accentText)
                        }
                        .help(Self.repositoryURL.absoluteString)
                    }
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Settings")
    }

    private var appHeader: some View {
        HStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("SnifLeaf")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Text("HTTP and HTTPS inspector for macOS, built on mitmproxy.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A titled group of rows, like a section in a grouped form.
private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .kerning(0.44)
                .foregroundStyle(theme.text3)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                content()
            }
            .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// One row: a label on the left and a control on the right. Without a label the
/// content starts at the left edge.
private struct SettingsRow<Content: View>: View {
    var label: String? = nil
    var showsDivider = true
    @ViewBuilder let content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            if let label {
                Text(label)
                    .foregroundStyle(theme.text1)
                Spacer(minLength: 12)
            }
            content()
            if label == nil {
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 16)
        .frame(minHeight: 40)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle().fill(theme.line).frame(height: 1)
            }
        }
    }
}

// MARK: - Preview
struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .previewDisplayName("Settings View")
    }
}
