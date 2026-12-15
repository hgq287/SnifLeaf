//
//  SettingsPresentation.swift
//  SnifLeaf-macOS
//
//  Small text helpers for the Settings screen. Foundation only, so the unit tests can
//  build it without the app.
//

import Foundation

enum AppVersionText {
    /// The version shown in About, like "1.2.0" or "1.2.0 (45)" when the build number
    /// adds something. Reads the values from the app's Info.plist.
    static func make(infoDictionary: [String: Any]?) -> String {
        let version = (infoDictionary?["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let build = (infoDictionary?["CFBundleVersion"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        switch (version.isEmpty, build.isEmpty) {
        case (true, true): return "Unknown"
        case (true, false): return build
        case (false, true): return version
        case (false, false): return build == version ? version : "\(version) (\(build))"
        }
    }
}
