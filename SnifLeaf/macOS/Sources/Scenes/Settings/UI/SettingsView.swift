//
//  SettingsView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 12/6/25.
//
//  Appearance, privacy, retention, and About sections.
//

import SwiftUI
import AppKit
import Shared
import SnifLeafApplication

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage(AppearanceStorageKey.mode) private var appearance: AppearanceMode = .defaultMode
    @AppStorage(AppearanceStorageKey.highContrast) private var highContrast = false
    @AppStorage(HeaderRedactionPolicy.userDefaultsKey) private var redactSensitiveHeaders = true
    @AppStorage(SecretRedactionPolicy.userDefaultsKey) private var redactSecretsBeforeSaving = true
    @AppStorage(SecretRedactionPolicy.keepOriginalsUserDefaultsKey) private var keepSecretOriginals = false
    @AppStorage(RetentionStorageKey.maxAgeDays) private var retentionMaxAgeDays = AppConfig.defaultRetentionDays
    @AppStorage(RetentionStorageKey.maxRowCount) private var retentionMaxRowCount = AppConfig.defaultRetentionMaxRows

    @State private var cleanupStatus: String?
    @State private var isCleaningUp = false

    private static let repositoryURL = URL(string: "https://github.com/hgq287/SnifLeaf")!

    @Environment(\.theme) private var theme

    var body: some View {
        PageContainer {
            VStack(alignment: .leading, spacing: 20) {
                appHeader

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

                SettingsGroup(title: "Privacy") {
                    SettingsRow(label: "Redact sensitive headers") {
                        VStack(alignment: .trailing, spacing: 4) {
                            Toggle("Redact sensitive headers", isOn: $redactSensitiveHeaders)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .labelsHidden()
                            Text("Replaces Authorization, Proxy-Authorization, Cookie, and Set-Cookie values with [redacted] before saving.")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.text3)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    SettingsRow(label: "Redact secrets before saving") {
                        VStack(alignment: .trailing, spacing: 4) {
                            Toggle("Redact secrets before saving", isOn: $redactSecretsBeforeSaving)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .labelsHidden()
                            Text("Scans URLs, headers, and bodies using secret-rules.json and replaces matched tokens with placeholders before writing to SQLite.")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.text3)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    SettingsRow(label: "Keep original values") {
                        VStack(alignment: .trailing, spacing: 4) {
                            Toggle("Keep original values", isOn: $keepSecretOriginals)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .labelsHidden()
                            Text("Off by default. When on, unredacted values are stored locally only on this Mac, clearly marked, and never exported unless requested.")
                                .font(.system(size: 11))
                                .foregroundStyle(keepSecretOriginals ? theme.warn : theme.text3)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    SettingsRow(label: "Masking preview", showsDivider: false) {
                        let sample = "Authorization: Bearer sk-ant-api03-SAMPLEKEYVALUE1234567890ABCDEF"
                        let preview = appState.secretsInteractor.previewMasking(sampleText: sample)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Before: \(preview.before)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(theme.text3)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("After:  \(preview.after)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(theme.ok)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(8)
                        .background(theme.bgInset, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.hair, lineWidth: 1))
                        .frame(maxWidth: 360, alignment: .leading)
                    }
                }

                SettingsGroup(title: "Storage Retention") {
                    SettingsRow(label: "Delete requests older than") {
                        Picker("Delete requests older than", selection: $retentionMaxAgeDays) {
                            Text("Never").tag(0)
                            Text("3 days").tag(3)
                            Text("7 days").tag(7)
                            Text("30 days").tag(30)
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                    SettingsRow(label: "Maximum stored requests") {
                        Picker("Maximum stored requests", selection: $retentionMaxRowCount) {
                            Text("Unlimited").tag(0)
                            Text("10,000").tag(10_000)
                            Text("50,000").tag(50_000)
                            Text("100,000").tag(100_000)
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                    SettingsRow(label: "Run cleanup", showsDivider: false) {
                        HStack(spacing: 10) {
                            if let cleanupStatus {
                                Text(cleanupStatus)
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.text3)
                            }
                            Button(isCleaningUp ? "Cleaning..." : "Clean Up Now") {
                                runCleanup()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isCleaningUp)
                        }
                    }
                }


                SettingsGroup(title: "Rules and Presets") {
                    SettingsRow(label: "URL categories") {
                        ruleFileControls(name: "category-rules.json", url: AppConfig.categoryRulesURL)
                    }
                    SettingsRow(label: "Secret rules") {
                        ruleFileControls(name: "secret-rules.json", url: AppConfig.secretRulesURL)
                    }
                    SettingsRow(label: "App presets") {
                        ruleFileControls(name: "app-presets.json", url: AppPresetCatalog.defaultOverrideURL())
                    }
                    SettingsRow(label: "Add or fix a rule", showsDivider: false) {
                        Text("Rules are plain JSON files. Put a copy in Application Support, then send a pull request on GitHub.")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.text3)
                            .multilineTextAlignment(.trailing)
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

    private func runCleanup() {
        isCleaningUp = true
        cleanupStatus = nil
        Task { @MainActor in
            let removed = await appState.runRetentionCleanup()
            cleanupStatus = removed == 0 ? "Nothing to remove." : "Removed \(removed.formatted()) requests."
            isCleaningUp = false
        }
    }


    private func ruleFileControls(name: String, url: URL) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(name)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(theme.text2)
                Text(FileManager.default.fileExists(atPath: url.path) ? "Custom file in Application Support" : "Using the bundled file")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
            }
            Button("Show in Finder") {
                revealRuleFile(url)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func revealRuleFile(_ url: URL) {
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(folder)
        }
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

private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(theme.text3)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
        }
    }
}

private struct SettingsRow<Content: View>: View {
    var label: String? = nil
    var showsDivider = true
    @ViewBuilder var content: () -> Content
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let label {
                    Text(label)
                        .font(.system(size: 13))
                        .foregroundStyle(theme.text1)
                    Spacer(minLength: 12)
                }
                content()
                if label == nil {
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            if showsDivider {
                Rectangle()
                    .fill(theme.line)
                    .frame(height: 1)
                    .padding(.leading, 14)
            }
        }
    }
}
