//
//  SecretsView.swift
//  SnifLeaf-macOS
//
//  Dedicated Secrets screen (Stage 5) using v4 design tokens:
//  masking settings, local-only keep originals toggle, live before and after
//  masking preview, filterable findings table with jump to request,
//  undoable Mask Earlier Requests sheet, and active secret rules list.
//

import SwiftUI
import SnifLeafDomain
import SnifLeafApplication

struct SecretsView: View {
    @ObservedObject var interactor: SecretsInteractor
    let onInspectLog: (Int64) -> Void

    @AppStorage(SecretRedactionPolicy.userDefaultsKey) private var redactSecretsBeforeSaving = true
    @AppStorage(SecretRedactionPolicy.keepOriginalsUserDefaultsKey) private var keepOriginalValues = false

    @State private var sampleInput = "Authorization: Bearer sk-ant-api03-SAMPLEKEYVALUE1234567890ABCDEF"
    @State private var sampleLocation: SecretLocation = .requestHeader
    @State private var showMaskEarlierSheet = false
    @State private var showClearOriginalsConfirm = false

    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerSection

                if let banner = interactor.statusBanner {
                    statusBannerView(banner)
                }

                if let error = interactor.errorMessage {
                    errorBannerView(error)
                }

                HStack(alignment: .top, spacing: 16) {
                    maskingSettingsCard
                    maskingPreviewCard
                }

                findingsSection
                rulesSection
            }
            .padding(20)
            .frame(maxWidth: 1120, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.bgPage)
        .onAppear {
            interactor.refresh()
        }
        .sheet(isPresented: $showMaskEarlierSheet) {
            maskEarlierSheet
        }
        .alert("Clear Saved Originals?", isPresented: $showClearOriginalsConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Clear Originals", role: .destructive) {
                Task { await interactor.clearSavedOriginals() }
            }
        } message: {
            Text("This deletes all unredacted local copies from SQLite. Your masked requests stay intact.")
        }
    }

    // MARK: Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "key.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 38, height: 38)
                .background(theme.bgSelected, in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 2) {
                Text("Secrets in your traffic")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Text("API keys, tokens, passwords, and private keys found in captured traffic. Values are masked before saving by default.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
            }

            Spacer()

            Button {
                interactor.refresh()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func statusBannerView(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(theme.ok)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(theme.text1)
            Spacer()
            if interactor.canUndoLastMasking {
                Button("Undo") {
                    Task { await interactor.undoLastMasking() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line, lineWidth: 1))
    }

    private func errorBannerView(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(theme.errorText)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(theme.text1)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.errorText.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.errorText.opacity(0.35), lineWidth: 1))
    }

    // MARK: Masking Settings Card

    private var maskingSettingsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            cardHeader(title: "Masking", icon: "lock.shield")

            VStack(alignment: .leading, spacing: 0) {
                settingRow(
                    title: "Mask secrets before saving",
                    subtitle: "On by default. Matched values are replaced with placeholders before writing to SQLite."
                ) {
                    Toggle("Mask secrets before saving", isOn: $redactSecretsBeforeSaving)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                }

                Divider().overlay(theme.hair)

                settingRow(
                    title: "Keep original values",
                    subtitle: "Off by default. Originals are stored locally only on this Mac, clearly marked, and never exported unless you ask."
                ) {
                    Toggle("Keep original values", isOn: $keepOriginalValues)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                }

                if keepOriginalValues {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.warn)
                        Text("Warning: unredacted values are saved in a separate local table while this is on.")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.text2)
                        Spacer()
                        Button("Clear Originals") {
                            showClearOriginalsConfirm = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(theme.warn.opacity(0.12))
                }

                Divider().overlay(theme.hair)

                settingRow(
                    title: "Requests saved before masking",
                    subtitle: "Scan already saved requests with the current rules. Shows a preview first and supports undo."
                ) {
                    Button("Mask Earlier Requests...") {
                        showMaskEarlierSheet = true
                        Task { await interactor.prepareMaskEarlierRequests() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
        .frame(maxWidth: .infinity)
    }

    private func settingRow<Control: View>(
        title: String,
        subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.text1)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
            }
            Spacer()
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: Before and After Masking Preview Card

    private var maskingPreviewCard: some View {
        let result = interactor.previewMasking(sampleText: sampleInput, location: sampleLocation)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                cardHeader(title: "Before and after preview", icon: "eye.slash")
                Spacer()
                Picker("Location", selection: $sampleLocation) {
                    ForEach(SecretLocation.allCases, id: \.self) { loc in
                        Text(loc.title).tag(loc)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 135)
                .padding(.trailing, 12)
            }

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("CAPTURED (SAMPLE INPUT)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.text3)
                    TextField("Paste a fake key or token to test rules", text: $sampleInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.text1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.line, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("SAVED TO SQLITE")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.text3)
                    Text(result.after.isEmpty ? "(empty)" : result.after)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(result.findings.isEmpty ? theme.text2 : theme.ok)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(theme.bgInset, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.hair, lineWidth: 1))
                }

                if result.findings.isEmpty {
                    Text("No secret rule matched this sample.")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.text3)
                } else {
                    HStack(spacing: 6) {
                        Text("Matched:")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.text2)
                        ForEach(result.findings) { finding in
                            Text("\(finding.ruleName) (\(finding.severity.title))")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(severityColor(finding.severity))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(severityColor(finding.severity).opacity(0.14), in: Capsule())
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
        .frame(maxWidth: .infinity)
    }

    // MARK: Findings Table

    private var findingsSection: some View {
        let items = interactor.filteredRows
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                cardHeader(title: "Found in this capture", icon: "key")
                Text("\(items.count)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.text2)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(theme.bgInset, in: Capsule())
                Spacer()
            }

            // Filters bar
            HStack(spacing: 8) {
                TextField("Filter findings", text: $interactor.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .frame(width: 190, height: 26)
                    .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.line, lineWidth: 1))

                Picker("Rule", selection: $interactor.selectedRuleId) {
                    Text("All rules").tag(String?.none)
                    ForEach(interactor.availableRules, id: \.id) { rule in
                        Text(rule.name).tag(Optional(rule.id))
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 150)

                Picker("Host", selection: $interactor.selectedHost) {
                    Text("All hosts").tag(String?.none)
                    ForEach(interactor.availableHosts, id: \.self) { host in
                        Text(host).tag(Optional(host))
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 150)

                Picker("App", selection: $interactor.selectedProcess) {
                    Text("All apps").tag(String?.none)
                    ForEach(interactor.availableProcesses, id: \.self) { app in
                        Text(app).tag(Optional(app))
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 130)

                Picker("Severity", selection: $interactor.selectedSeverity) {
                    Text("All severities").tag(SecretSeverity?.none)
                    ForEach(SecretSeverity.allCases, id: \.self) { sev in
                        Text(sev.title).tag(Optional(sev))
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 115)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(theme.bgInset)

            Divider().overlay(theme.hair)

            if interactor.isLoading {
                HStack {
                    Spacer()
                    ProgressView().controlSize(.small)
                    Text("Loading findings...")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text3)
                    Spacer()
                }
                .padding(24)
            } else if items.isEmpty {
                VStack(spacing: 6) {
                    Text("No secret findings match the current filters.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.text2)
                    Text("Captured requests with detected API keys, tokens, or passwords appear here automatically.")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.text3)
                }
                .frame(maxWidth: .infinity)
                .padding(28)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(items) { row in
                        findingRowView(row)
                        Divider().overlay(theme.hair)
                    }
                }
            }
        }
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
    }

    private func findingRowView(_ row: SecretFindingRow) -> some View {
        HStack(spacing: 10) {
            Text(row.finding.severity.title.uppercased())
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(severityColor(row.finding.severity))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(severityColor(row.finding.severity).opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                .frame(width: 62, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.finding.ruleName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.text1)
                Text("\(row.processName)  \(row.host)\(row.path)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.text3)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(row.finding.location.title)
                .font(.system(size: 11))
                .foregroundStyle(theme.text2)
                .frame(width: 110, alignment: .leading)

            Text(row.finding.maskedPreview)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.text2)
                .lineLimit(1)
                .frame(width: 130, alignment: .leading)

            Text(row.timestamp, style: .time)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.text3)
                .frame(width: 72, alignment: .trailing)

            Button("Open") {
                onInspectLog(row.logId)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: Active Rules Card

    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                cardHeader(title: "Active secret rules", icon: "list.bullet.rectangle")
                Text("\(interactor.rules.count)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.text2)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(theme.bgInset, in: Capsule())
                Spacer()
                Text("secret-rules.json")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.text3)
                    .padding(.trailing, 14)
            }

            Divider().overlay(theme.hair)

            LazyVStack(spacing: 0) {
                ForEach(interactor.rules, id: \.id) { rule in
                    HStack(spacing: 10) {
                        Text(rule.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.text1)
                            .frame(width: 220, alignment: .leading)
                        Text(rule.severity.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(severityColor(rule.severity))
                            .frame(width: 70, alignment: .leading)
                        Text(rule.placeholder)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(theme.text2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(rule.positiveExamples.count + rule.negativeExamples.count) examples")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.text3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    Divider().overlay(theme.hair)
                }
            }
        }
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
    }

    // MARK: Mask Earlier Requests Sheet

    private var maskEarlierSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mask Earlier Requests")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.text1)
                    Text("Apply the current secret rules to requests already stored in SQLite.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text2)
                }
                Spacer()
                Button("Close") { showMaskEarlierSheet = false }
                    .keyboardShortcut(.cancelAction)
            }

            if interactor.isScanningEarlier {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Scanning stored requests...")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text2)
                }
                .padding(.vertical, 16)
            } else if interactor.isMaskingEarlier {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: interactor.maskingProgress)
                    Text("Masking stored requests... \(Int(interactor.maskingProgress * 100))%")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text2)
                }
                .padding(.vertical, 16)
            } else if interactor.previewItems.isEmpty {
                Text("All saved requests are already clean under the current rules.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
                    .padding(.vertical, 16)
            } else {
                Text("Will update \(interactor.previewItems.count) \(interactor.previewItems.count == 1 ? "request" : "requests"):")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.text1)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(interactor.previewItems.prefix(100)) { item in
                            HStack(spacing: 8) {
                                Text(item.method)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.accent)
                                    .frame(width: 44, alignment: .leading)
                                Text("\(item.host)\(item.path)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(theme.text1)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(item.locations.joined(separator: ", "))
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.text3)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(theme.bgInset, in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
                .frame(maxHeight: 220)

                Text(keepOriginalValues
                     ? "Keep original values is on, so local originals will be saved and you can also undo right after."
                     : "Keep original values is off. You can undo right after this run while the app stays open.")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
            }

            HStack {
                Spacer()
                Button("Cancel") { showMaskEarlierSheet = false }
                    .buttonStyle(.bordered)
                Button("Mask \(interactor.previewItems.count) \(interactor.previewItems.count == 1 ? "Request" : "Requests")") {
                    Task {
                        await interactor.applyMaskEarlierRequests()
                        showMaskEarlierSheet = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(interactor.previewItems.isEmpty || interactor.isScanningEarlier || interactor.isMaskingEarlier)
            }
        }
        .padding(18)
        .frame(width: 560)
        .background(theme.bgWindow)
    }

    // MARK: Helpers

    private func cardHeader(title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.text2)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.text1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func severityColor(_ severity: SecretSeverity) -> Color {
        switch severity {
        case .high: return theme.danger
        case .medium: return theme.warn
        case .low: return theme.info
        }
    }
}
