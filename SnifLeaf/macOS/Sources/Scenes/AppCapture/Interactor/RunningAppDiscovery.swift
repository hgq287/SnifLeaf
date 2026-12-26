//
//  RunningAppDiscovery.swift
//  SnifLeaf-macOS
//
//  Discovers running macOS apps for per-app local capture toggles.
//

import Foundation
import AppKit
import Shared

@MainActor
final class RunningAppDiscovery: ObservableObject {
    @Published private(set) var runningApps: [RunningAppEntry] = []

    init() {
        refresh()
    }

    func refresh() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier

        let discovered: [RunningAppEntry] = NSWorkspace.shared.runningApplications.compactMap { app in
            let pid = app.processIdentifier
            guard pid > 0, pid != ownPID else { return nil }
            if let ownBundleID, app.bundleIdentifier == ownBundleID {
                return nil
            }
            guard app.activationPolicy == .regular || app.activationPolicy == .accessory else {
                return nil
            }
            let execName = app.executableURL?.lastPathComponent
                ?? app.localizedName
                ?? ""
            let cleanedExec = execName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanedExec.isEmpty else { return nil }
            let displayName = app.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
            return RunningAppEntry(
                displayName: (displayName?.isEmpty == false ? displayName! : cleanedExec),
                executableName: cleanedExec,
                pid: pid,
                bundleIdentifier: app.bundleIdentifier
            )
        }

        // Deduplicate by executable name (keeping first running instance) and sort alphabetically.
        var seen: Set<String> = []
        var unique: [RunningAppEntry] = []
        for entry in discovered.sorted(by: { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }) {
            let key = entry.executableName.lowercased()
            if seen.insert(key).inserted {
                unique.append(entry)
            }
        }
        runningApps = unique
    }
}
