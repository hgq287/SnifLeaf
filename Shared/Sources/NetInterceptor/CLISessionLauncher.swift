//
//  CLISessionLauncher.swift
//  Shared
//
//  Builds scoped proxy environment variables and shell commands for CLI tools
//  like Claude Code and Codex CLI without turning on a system proxy.
//

import Foundation

public enum CLISessionPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case claudeCode
    case codexCLI
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .codexCLI: return "Codex CLI"
        case .custom: return "Custom Command"
        }
    }

    public var defaultCommand: String {
        switch self {
        case .claudeCode: return "claude"
        case .codexCLI: return "codex"
        case .custom: return ""
        }
    }

    public var caEnvSummary: String {
        switch self {
        case .claudeCode: return "HTTPS_PROXY + NODE_EXTRA_CA_CERTS"
        case .codexCLI: return "HTTPS_PROXY + CODEX_CA_CERTIFICATE"
        case .custom: return "HTTPS_PROXY + standard CA env vars"
        }
    }
}

public struct CLISessionConfiguration: Equatable, Sendable {
    public var preset: CLISessionPreset
    public var listenHost: String
    public var listenPort: Int
    public var caCertificateURL: URL
    public var workingDirectory: String?
    public var customCommand: String?
    public var sourceAppLabel: String?
    public var includeAttributionCredentials: Bool

    public init(
        preset: CLISessionPreset,
        listenHost: String = "127.0.0.1",
        listenPort: Int = 8080,
        caCertificateURL: URL,
        workingDirectory: String? = nil,
        customCommand: String? = nil,
        sourceAppLabel: String? = nil,
        includeAttributionCredentials: Bool = true
    ) {
        self.preset = preset
        self.listenHost = listenHost
        self.listenPort = listenPort
        self.caCertificateURL = caCertificateURL
        self.workingDirectory = workingDirectory
        self.customCommand = customCommand
        self.sourceAppLabel = sourceAppLabel
        self.includeAttributionCredentials = includeAttributionCredentials
    }

    /// The source app label attached to requests from this session.
    public var effectiveSourceAppLabel: String {
        if let custom = sourceAppLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return preset.title
    }

    /// The command to execute in the scoped shell, or nil when launching an interactive shell.
    public var effectiveCommand: String? {
        if let custom = customCommand?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        let fallback = preset.defaultCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? nil : fallback
    }
}

public enum CLISessionLaunchError: LocalizedError, Equatable {
    case terminalLaunchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .terminalLaunchFailed(let details):
            return "Could not open Terminal.app: \(details)"
        }
    }
}

public enum CLISessionLauncher {
    /// Builds the HTTP proxy URL, optionally carrying SnifLeaf's internal attribution credentials.
    /// SnifLeaf's mitmproxy addon reads and strips these credentials so they never reach upstream servers.
    public static func proxyURL(
        host: String,
        port: Int,
        sourceAppLabel: String? = nil,
        includeAttributionCredentials: Bool = true
    ) -> String {
        if includeAttributionCredentials,
           let label = sourceAppLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
           !label.isEmpty {
            var allowed = CharacterSet.urlUserAllowed
            allowed.remove(charactersIn: ":@/?#[]")
            let encoded = label.addingPercentEncoding(withAllowedCharacters: allowed) ?? label
            return "http://snifleaf:\(encoded)@\(host):\(port)"
        }
        return "http://\(host):\(port)"
    }

    /// Ordered environment variables for the given CLI session configuration.
    public static func environmentVariables(for config: CLISessionConfiguration) -> [(key: String, value: String)] {
        let label = config.effectiveSourceAppLabel
        let proxy = proxyURL(
            host: config.listenHost,
            port: config.listenPort,
            sourceAppLabel: label,
            includeAttributionCredentials: config.includeAttributionCredentials
        )
        let certPath = config.caCertificateURL.path

        var env: [(key: String, value: String)] = [
            ("HTTP_PROXY", proxy),
            ("HTTPS_PROXY", proxy),
            ("SNIFLEAF_SOURCE_APP", label),
        ]

        switch config.preset {
        case .claudeCode:
            env.append(("NODE_EXTRA_CA_CERTS", certPath))
        case .codexCLI:
            env.append(("CODEX_CA_CERTIFICATE", certPath))
        case .custom:
            env.append(("SSL_CERT_FILE", certPath))
            env.append(("REQUESTS_CA_BUNDLE", certPath))
            env.append(("NODE_EXTRA_CA_CERTS", certPath))
            env.append(("CODEX_CA_CERTIFICATE", certPath))
        }

        return env
    }

    /// Safely single-quotes a string for POSIX shells (zsh, bash, sh).
    public static func shellQuote(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    /// Builds a ready-to-run shell command line for the given configuration.
    public static func shellCommand(for config: CLISessionConfiguration) -> String {
        var parts: [String] = []

        if let dir = config.workingDirectory?.trimmingCharacters(in: .whitespacesAndNewlines), !dir.isEmpty {
            parts.append("cd \(shellQuote(dir))")
        }

        let envAssignments = environmentVariables(for: config)
            .map { "\($0.key)=\(shellQuote($0.value))" }
            .joined(separator: " ")

        if let command = config.effectiveCommand {
            parts.append("\(envAssignments) \(command)")
        } else {
            let exportLine = environmentVariables(for: config)
                .map { "export \($0.key)=\(shellQuote($0.value))" }
                .joined(separator: "; ")
            parts.append("\(exportLine); exec \"${SHELL:-/bin/zsh}\"")
        }

        return parts.joined(separator: " && ")
    }

    /// Escapes a string for use inside an AppleScript double-quoted string literal.
    public static func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Opens Terminal.app and runs the scoped CLI session command.
    public static func launchInTerminal(config: CLISessionConfiguration) throws {
        let command = shellCommand(for: config)
        let escaped = appleScriptEscape(command)
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw CLISessionLaunchError.terminalLaunchFailed(error.localizedDescription)
        }

        if process.terminationStatus != 0 {
            let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit code \(process.terminationStatus)"
            throw CLISessionLaunchError.terminalLaunchFailed(message)
        }
    }
}
