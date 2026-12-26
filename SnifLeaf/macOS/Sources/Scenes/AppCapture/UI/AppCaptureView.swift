//
//  AppCaptureView.swift
//  SnifLeaf-macOS
//
//  Stage 2 per-app capture workspace:
//  1. Switch between Regular Proxy and Per-App Local Capture (--mode local:<spec>).
//  2. Launch scoped CLI sessions (Claude Code, Codex CLI, Custom) with no system approval needed.
//  3. Toggle presets (Cursor, Claude Code, Codex) and running macOS apps for local capture.
//

import SwiftUI
import AppKit
import Shared

struct AppCaptureView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var proxyManager: MitmProcessManager
    @Environment(\.theme) private var theme

    @StateObject private var appDiscovery = RunningAppDiscovery()

    // Capture mode and local app selection
    @State private var selectedMode: CaptureModeKind = .regular
    @State private var enabledPresetIDs: Set<String> = ["cursor"]
    @State private var includeChildrenPresetIDs: Set<String> = ["cursor"]
    @State private var selectedRunningExecutables: Set<String> = []
    @State private var customExecutableInput: String = ""
    @State private var customExecutables: [String] = []
    @State private var appSearchText: String = ""

    // CLI session launcher state
    @State private var cliPreset: CLISessionPreset = .claudeCode
    @State private var cliWorkingDirectory: String = ""
    @State private var cliCustomCommand: String = ""
    @State private var cliSourceLabel: String = ""
    @State private var cliFeedbackMessage: String?
    @State private var cliErrorMessage: String?
    @State private var captureActionError: String?

    private var caCertificateURL: URL {
        AppConfig.mitmproxyConfigURL.appendingPathComponent("mitmproxy-ca-cert.pem")
    }

    private var caCertificateExists: Bool {
        FileManager.default.fileExists(atPath: caCertificateURL.path)
    }

    private var cliConfiguration: CLISessionConfiguration {
        CLISessionConfiguration(
            preset: cliPreset,
            listenHost: proxyManager.listenHost,
            listenPort: proxyManager.listenPort,
            caCertificateURL: caCertificateURL,
            workingDirectory: cliWorkingDirectory,
            customCommand: cliCustomCommand,
            sourceAppLabel: cliSourceLabel.isEmpty ? nil : cliSourceLabel,
            includeAttributionCredentials: true
        )
    }

    private var generatedCLICommand: String {
        CLISessionLauncher.shellCommand(for: cliConfiguration)
    }

    private var expandedLocalTargets: [String] {
        let extra = Array(selectedRunningExecutables).sorted() + customExecutables
        return LocalCaptureSpecBuilder.expandedExecutables(
            presets: AppCapturePreset.builtIn,
            enabledPresetIDs: enabledPresetIDs,
            includeChildrenForPresetIDs: includeChildrenPresetIDs,
            customTargets: extra
        )
    }

    private var computedLocalSpec: String {
        LocalCaptureSpecBuilder.normalizedSpec(from: expandedLocalTargets)
    }

    private var filteredRunningApps: [RunningAppEntry] {
        let query = appSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return appDiscovery.runningApps }
        return appDiscovery.runningApps.filter { app in
            app.displayName.localizedCaseInsensitiveContains(query)
                || app.executableName.localizedCaseInsensitiveContains(query)
                || String(app.pid).contains(query)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                captureModeCard
                cliLauncherCard
                guiAppCaptureCard
                setupGuidanceCard
            }
            .padding(24)
            .frame(maxWidth: 940, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.bgContent)
        .onAppear {
            selectedMode = proxyManager.captureMode
            appDiscovery.refresh()
        }
        .onChange(of: computedLocalSpec) { _, newSpec in
            if proxyManager.isProxyRunning && proxyManager.captureMode == .localApps {
                proxyManager.updateLocalInterceptSpec(newSpec)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("App Capture")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.text1)
            Text("Capture one CLI session or chosen macOS apps without turning on a system proxy.")
                .font(.system(size: 12))
                .foregroundStyle(theme.text3)
        }
    }

    // MARK: Capture Mode Card

    private var captureModeCard: some View {
        ProxyPanel(title: "Capture Mode", symbol: "dot.radiowaves.left.and.right") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Capture Mode", selection: $selectedMode) {
                    ForEach(CaptureModeKind.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Text(selectedMode.shortDescription)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)

                HStack(spacing: 10) {
                    Button(action: applyAndStartOrRestart) {
                        Label(primaryActionTitle, systemImage: primaryActionIcon)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedMode == .localApps && computedLocalSpec.isEmpty)

                    if proxyManager.isProxyRunning {
                        Button("Stop Capture") {
                            proxyManager.stopProxy()
                        }
                        .buttonStyle(.bordered)
                    }

                    Spacer()

                    Text(activeStatusText)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(theme.text3)
                }

                if selectedMode == .localApps && computedLocalSpec.isEmpty {
                    Text("Pick at least one preset or running app below before starting Per-App Local Capture.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.errorText)
                }

                if let captureActionError {
                    Text(captureActionError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.errorText)
                }
            }
            .padding(16)
        }
    }

    // MARK: CLI Session Launcher Card

    private var cliLauncherCard: some View {
        ProxyPanel(title: "CLI Session Launcher (Ready Now)", symbol: "terminal") {
            VStack(alignment: .leading, spacing: 12) {
                Text("Run Claude Code, Codex CLI, or any shell command through SnifLeaf's local proxy. No system extension approval is needed, and only that session gets captured.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)

                Picker("CLI Preset", selection: $cliPreset) {
                    ForEach(CLISessionPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Working folder (optional)")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.text3)
                        TextField("/path/to/project", text: $cliWorkingDirectory)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Command (optional override)")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.text3)
                        TextField(
                            cliPreset.defaultCommand.isEmpty ? "Leave blank for an interactive shell" : cliPreset.defaultCommand,
                            text: $cliCustomCommand
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Command preview")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.text3)
                        Spacer()
                        Text(cliPreset.caEnvSummary)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.text3)
                    }

                    Text(generatedCLICommand)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(theme.text1)
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(theme.lineStrong, lineWidth: 1)
                        )
                }

                HStack(spacing: 10) {
                    Button {
                        copyCLICommand()
                    } label: {
                        Label("Copy Command", systemImage: "doc.on.doc")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)

                    Button {
                        launchCLISession()
                    } label: {
                        Label("Launch in Terminal", systemImage: "play.fill")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!proxyManager.isProxyRunning)

                    if !proxyManager.isProxyRunning {
                        Text("Start capture first to launch a live session.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.text3)
                    }

                    Spacer()
                }

                HStack(spacing: 6) {
                    Image(systemName: caCertificateExists ? "checkmark.circle.fill" : "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(caCertificateExists ? Color.green : theme.text3)
                    Text(
                        caCertificateExists
                            ? "CA certificate ready at \(caCertificateURL.path)"
                            : "CA certificate will be created automatically when you start capture."
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
                    .lineLimit(1)
                    .truncationMode(.middle)
                }

                if let cliFeedbackMessage {
                    Text(cliFeedbackMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.accentText)
                }

                if let cliErrorMessage {
                    Text(cliErrorMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.errorText)
                }
            }
            .padding(16)
        }
    }

    // MARK: GUI App Capture Card

    private var guiAppCaptureCard: some View {
        ProxyPanel(title: "GUI App Capture (--mode local)", symbol: "app.badge.checkmark") {
            VStack(alignment: .leading, spacing: 14) {
                Text("Toggle presets or running macOS apps below. Multi-process apps like Cursor open network connections from helper and Node.js child processes, so you can include child processes with one switch.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)

                // Presets
                VStack(alignment: .leading, spacing: 8) {
                    Text("Presets")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.text2)

                    ForEach(AppCapturePreset.builtIn) { preset in
                        presetRow(preset)
                    }
                }

                Divider()

                // Running apps list
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Running Apps")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.text2)
                        Spacer()
                        TextField("Filter apps or PID", text: $appSearchText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                            .frame(width: 180)
                        Button {
                            appDiscovery.refresh()
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(filteredRunningApps) { app in
                                runningAppRow(app)
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                    .padding(6)
                    .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(theme.line, lineWidth: 1)
                    )
                }

                // Custom executable / PID input
                HStack(spacing: 8) {
                    TextField("Add executable name or PID (for example curl or 4123)", text: $customExecutableInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onSubmit { addCustomExecutable() }
                    Button("Add") {
                        addCustomExecutable()
                    }
                    .buttonStyle(.bordered)
                    .disabled(customExecutableInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if !customExecutables.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(customExecutables, id: \.self) { item in
                            Button {
                                customExecutables.removeAll { $0 == item }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(item)
                                        .font(.system(size: 11, design: .monospaced))
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(theme.bgRaised2, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Active spec preview
                VStack(alignment: .leading, spacing: 4) {
                    Text("Local capture mode argument")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.text3)
                    Text(
                        computedLocalSpec.isEmpty
                            ? "No apps selected"
                            : "--mode \(LocalCaptureSpecBuilder.modeArgument(forSpec: computedLocalSpec))"
                    )
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(theme.text1)
                    .textSelection(.enabled)
                }
            }
            .padding(16)
        }
    }

    private func presetRow(_ preset: AppCapturePreset) -> some View {
        let isEnabled = enabledPresetIDs.contains(preset.id)
        let includeChildren = includeChildrenPresetIDs.contains(preset.id)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Toggle(isOn: Binding(
                    get: { isEnabled },
                    set: { on in
                        if on { enabledPresetIDs.insert(preset.id) } else { enabledPresetIDs.remove(preset.id) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preset.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(theme.text1)
                        Text(preset.summary)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.text3)
                    }
                }
                .toggleStyle(.switch)

                Spacer()

                if isEnabled && !preset.childExecutables.isEmpty {
                    Toggle("Include child processes", isOn: Binding(
                        get: { includeChildren },
                        set: { on in
                            if on { includeChildrenPresetIDs.insert(preset.id) } else { includeChildrenPresetIDs.remove(preset.id) }
                        }
                    ))
                    .font(.system(size: 11))
                    .toggleStyle(.checkbox)
                }
            }

            if isEnabled {
                let names = includeChildren
                    ? (preset.primaryExecutables + preset.childExecutables)
                    : preset.primaryExecutables
                Text("Matches: \(names.joined(separator: ", "))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(theme.text3)
                    .padding(.leading, 46)
            }
        }
        .padding(.vertical, 4)
    }

    private func runningAppRow(_ app: RunningAppEntry) -> some View {
        let isSelected = selectedRunningExecutables.contains(app.executableName)
        return HStack(spacing: 8) {
            Toggle(isOn: Binding(
                get: { isSelected },
                set: { on in
                    if on {
                        selectedRunningExecutables.insert(app.executableName)
                    } else {
                        selectedRunningExecutables.remove(app.executableName)
                    }
                }
            )) {
                HStack(spacing: 6) {
                    Text(app.displayName)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text1)
                        .lineLimit(1)
                    Text(app.executableName)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.text3)
                        .lineLimit(1)
                    Spacer()
                    Text("PID \(app.pid)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(theme.text3)
                }
            }
            .toggleStyle(.checkbox)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
    }

    // MARK: Setup Guidance Card

    private var setupGuidanceCard: some View {
        ProxyPanel(title: "First-Time Setup and Limits", symbol: "checkmark.shield") {
            VStack(alignment: .leading, spacing: 10) {
                guidanceStep(
                    number: "1",
                    title: "Approve the macOS Network Extension (for GUI App Capture)",
                    body: "The first time you run Per-App Local Capture, macOS asks to approve org.mitmproxy.macos-redirector.network-extension in System Settings under General, Login Items & Extensions (or Privacy & Security). CLI Session Launcher does not need this approval."
                )
                guidanceStep(
                    number: "2",
                    title: "Trust SnifLeaf's CA certificate (for HTTPS bodies)",
                    body: "Open Keychain Access, add \(caCertificateURL.path), and set it to Always Trust. CLI tools launched with the CLI Session Launcher already point directly to this certificate file."
                )
                guidanceStep(
                    number: "3",
                    title: "macOS capture limits",
                    body: "On macOS, local capture intercepts outbound connections and their responses. HTTPS bodies require trusting the CA certificate, and apps that pin their own TLS certificates cannot have HTTPS bodies read."
                )

                HStack(spacing: 8) {
                    Button("Open System Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Reveal CA Folder") {
                        NSWorkspace.shared.activateFileViewerSelecting([AppConfig.mitmproxyConfigURL])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.top, 2)
            }
            .padding(16)
        }
    }

    private func guidanceStep(number: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accentText)
                .frame(width: 20, height: 20)
                .background(theme.bgRaised2, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Text(body)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Actions

    private var primaryActionTitle: String {
        if !proxyManager.isProxyRunning {
            return "Start \(selectedMode.title)"
        }
        if proxyManager.captureMode != selectedMode {
            return "Switch to \(selectedMode.title)"
        }
        return "Restart Capture"
    }

    private var primaryActionIcon: String {
        proxyManager.isProxyRunning ? "arrow.clockwise" : "play.fill"
    }

    private var activeStatusText: String {
        if !proxyManager.isProxyRunning {
            return "Stopped"
        }
        switch proxyManager.captureMode {
        case .regular:
            return "Running: regular on \(proxyManager.listenAddressDisplay)"
        case .localApps:
            return "Running: \(LocalCaptureSpecBuilder.modeArgument(forSpec: proxyManager.localInterceptSpec))"
        }
    }

    private func applyAndStartOrRestart() {
        captureActionError = nil
        let specToUse = selectedMode == .localApps ? computedLocalSpec : ""
        Task {
            do {
                try await proxyManager.startProxy(mode: selectedMode, localSpec: specToUse)
            } catch {
                captureActionError = error.localizedDescription
            }
        }
    }

    private func addCustomExecutable() {
        let cleaned = customExecutableInput
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if !customExecutables.contains(where: { $0.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            customExecutables.append(cleaned)
        }
        customExecutableInput = ""
    }

    private func copyCLICommand() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(generatedCLICommand, forType: .string)
        cliErrorMessage = nil
        cliFeedbackMessage = "Copied command to clipboard."
    }

    private func launchCLISession() {
        cliErrorMessage = nil
        cliFeedbackMessage = nil
        do {
            try CLISessionLauncher.launchInTerminal(config: cliConfiguration)
            cliFeedbackMessage = "Opened \(cliPreset.title) in Terminal."
        } catch {
            cliErrorMessage = error.localizedDescription
        }
    }
}
