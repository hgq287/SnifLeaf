//
//  AppConfig.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 2/8/25.
//

import Foundation

enum RetentionStorageKey {
    static let maxAgeDays = "snifleaf.retention.maxAgeDays"
    static let maxRowCount = "snifleaf.retention.maxRowCount"
}

enum AppConfig {
    static let defaultRetentionDays = 7
    static let defaultRetentionMaxRows = 50_000
    static let defaultListenHost = "127.0.0.1"
    static let defaultListenPort = 8080

    private static var infoDictionary: [String: Any]? {
        Bundle.main.infoDictionary
    }

    static var databaseName: String {
        if let name = infoDictionary?["databaseName"] as? String, !name.isEmpty {
            return name
        }
        return "snifleaf.sqlite3"
    }

    /// SnifLeaf's private folder under Application Support (never synced to iCloud).
    static var appSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("SnifLeaf", isDirectory: true)
    }

    /// SQLite database path. Supports SNIFLEAF_DB_PATH environment override for testing.
    static var databaseURL: URL {
        if let overridePath = ProcessInfo.processInfo.environment["SNIFLEAF_DB_PATH"], !overridePath.isEmpty {
            return URL(fileURLWithPath: overridePath)
        }
        return appSupportDirectory.appendingPathComponent(databaseName)
    }

    /// SnifLeaf-owned mitmproxy CA and config directory (kept separate from ~/.mitmproxy).
    static var mitmproxyConfigURL: URL {
        if let overridePath = ProcessInfo.processInfo.environment["SNIFLEAF_MITM_CONFDIR"], !overridePath.isEmpty {
            return URL(fileURLWithPath: overridePath, isDirectory: true)
        }
        return appSupportDirectory.appendingPathComponent("mitmproxy", isDirectory: true)
    }

    /// Optional user-defined traffic category rules JSON file.
    static var categoryRulesURL: URL {
        appSupportDirectory.appendingPathComponent("category-rules.json")
    }

    /// Optional user-defined secret detection rules JSON file.
    static var secretRulesURL: URL {
        appSupportDirectory.appendingPathComponent("secret-rules.json")
    }

    /// Per-app allowed hosts policy JSON file.
    static var allowedHostsURL: URL {
        appSupportDirectory.appendingPathComponent("allowed-hosts.json")
    }

    /// Legacy sandboxed container DB path from earlier builds (read-only reference).
    static var legacySandboxedDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.datt.SnifLeaf/Data/Documents/snifleaf.sqlite3")
    }

    static var listenPort: Int {
        if let raw = ProcessInfo.processInfo.environment["SNIFLEAF_LISTEN_PORT"],
           let parsed = Int(raw), parsed > 0 && parsed <= 65535 {
            return parsed
        }
        return defaultListenPort
    }

    static var retentionMaxAgeDays: Int {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: RetentionStorageKey.maxAgeDays) == nil {
            return defaultRetentionDays
        }
        return defaults.integer(forKey: RetentionStorageKey.maxAgeDays)
    }

    static var retentionMaxRowCount: Int {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: RetentionStorageKey.maxRowCount) == nil {
            return defaultRetentionMaxRows
        }
        return defaults.integer(forKey: RetentionStorageKey.maxRowCount)
    }
}
