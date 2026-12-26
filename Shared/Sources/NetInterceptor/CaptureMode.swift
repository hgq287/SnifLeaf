//
//  CaptureMode.swift
//  Shared
//
//  Capture mode models, built-in app presets, and local capture spec formatting.
//

import Foundation

/// How SnifLeaf runs mitmproxy.
public enum CaptureModeKind: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Standard HTTP/HTTPS proxy on 127.0.0.1:<port>. Default and requires no system extension.
    case regular
    /// Per-app local capture using mitmproxy --mode local:<spec>, alongside the regular listener.
    case localApps

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .regular: return "Regular Proxy"
        case .localApps: return "Per-App Local Capture"
        }
    }

    public var shortDescription: String {
        switch self {
        case .regular:
            return "Listen on a local port for scoped CLI sessions or manual proxy settings."
        case .localApps:
            return "Capture chosen macOS apps directly without turning on a system proxy."
        }
    }
}

/// Built-in target presets for common developer tools.
public struct AppCapturePreset: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let name: String
    public let primaryExecutables: [String]
    public let childExecutables: [String]
    public let summary: String

    public init(
        id: String,
        name: String,
        primaryExecutables: [String],
        childExecutables: [String],
        summary: String
    ) {
        self.id = id
        self.name = name
        self.primaryExecutables = primaryExecutables
        self.childExecutables = childExecutables
        self.summary = summary
    }

    public static let cursor = AppCapturePreset(
        id: "cursor",
        name: "Cursor",
        primaryExecutables: ["Cursor"],
        childExecutables: [
            "Cursor Helper",
            "Cursor Helper (Renderer)",
            "Cursor Helper (Plugin)",
            "Cursor Helper (GPU)",
            "node",
        ],
        summary: "Cursor editor and its helper or Node.js child processes."
    )

    public static let claudeCode = AppCapturePreset(
        id: "claude-code",
        name: "Claude Code",
        primaryExecutables: ["claude"],
        childExecutables: ["node"],
        summary: "Claude Code CLI process and Node.js runtime."
    )

    public static let codex = AppCapturePreset(
        id: "codex",
        name: "Codex",
        primaryExecutables: ["codex"],
        childExecutables: ["node"],
        summary: "Codex CLI process and Node.js helpers."
    )

    public static let builtIn: [AppCapturePreset] = [
        .cursor,
        .claudeCode,
        .codex,
    ]
}

/// One running app or process discovered on macOS.
public struct RunningAppEntry: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let executableName: String
    public let pid: Int32
    public let bundleIdentifier: String?

    public init(
        displayName: String,
        executableName: String,
        pid: Int32,
        bundleIdentifier: String? = nil
    ) {
        self.id = "\(executableName)#\(pid)"
        self.displayName = displayName
        self.executableName = executableName
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
    }
}

/// Pure helpers for building mitmproxy local capture specs (--mode local:<spec>).
public enum LocalCaptureSpecBuilder {
    /// Expands enabled presets (with optional child processes) and custom executables into a clean list.
    public static func expandedExecutables(
        presets: [AppCapturePreset] = AppCapturePreset.builtIn,
        enabledPresetIDs: Set<String>,
        includeChildrenForPresetIDs: Set<String>,
        customTargets: [String]
    ) -> [String] {
        var ordered: [String] = []
        var seen: Set<String> = []

        func appendUnique(_ raw: String) {
            let cleaned = sanitizeToken(raw)
            guard !cleaned.isEmpty else { return }
            let key = cleaned.lowercased()
            if seen.insert(key).inserted {
                ordered.append(cleaned)
            }
        }

        for preset in presets where enabledPresetIDs.contains(preset.id) {
            for item in preset.primaryExecutables {
                appendUnique(item)
            }
            if includeChildrenForPresetIDs.contains(preset.id) {
                for child in preset.childExecutables {
                    appendUnique(child)
                }
            }
        }

        for target in customTargets {
            appendUnique(target)
        }

        return ordered
    }

    /// Formats the comma-separated target list, skipping blank items and duplicates.
    public static func normalizedSpec(from targets: [String]) -> String {
        var ordered: [String] = []
        var seen: Set<String> = []
        for raw in targets {
            let cleaned = sanitizeToken(raw)
            guard !cleaned.isEmpty else { continue }
            let key = cleaned.lowercased()
            if seen.insert(key).inserted {
                ordered.append(cleaned)
            }
        }
        return ordered.joined(separator: ",")
    }

    /// Formats the full mitmproxy --mode argument value, e.g. "local:Cursor,node".
    public static func modeArgument(forSpec spec: String) -> String {
        let cleaned = normalizedSpec(from: spec.split(separator: ",").map(String.init))
        if cleaned.isEmpty {
            return "local"
        }
        return "local:\(cleaned)"
    }

    private static func sanitizeToken(_ raw: String) -> String {
        let withoutCommas = raw.replacingOccurrences(of: ",", with: "")
        return withoutCommas.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
