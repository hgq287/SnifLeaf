//
//  AgentMonitorAnalyzer.swift
//  SnifLeafApplication
//
//  Pure analyzer that groups captured traffic by AI agent / app, compares hosts
//  against AllowedHostsPolicy, and produces heuristic leak and upload alerts.
//

import Foundation
import SnifLeafDomain

public struct AgentHostStat: Identifiable, Equatable, Sendable {
    public var id: String { host }
    public let host: String
    public let requestCount: Int
    public let bytesSent: Int
    public let bytesReceived: Int
    public let secretFindingsCount: Int
    public let isAllowed: Bool

    public init(
        host: String,
        requestCount: Int,
        bytesSent: Int,
        bytesReceived: Int,
        secretFindingsCount: Int,
        isAllowed: Bool
    ) {
        self.host = host
        self.requestCount = requestCount
        self.bytesSent = bytesSent
        self.bytesReceived = bytesReceived
        self.secretFindingsCount = secretFindingsCount
        self.isAllowed = isAllowed
    }
}

public struct AgentTrafficSummary: Identifiable, Equatable, Sendable {
    public var id: String { appName }
    public let appName: String
    public let isTrackedAgent: Bool
    public let requestCount: Int
    public let bytesSent: Int
    public let bytesReceived: Int
    public let secretFindingsCount: Int
    public let unknownHostCount: Int
    public let largeUnknownUploadsCount: Int
    public let hosts: [AgentHostStat]

    public var hasWarnings: Bool {
        secretFindingsCount > 0 || unknownHostCount > 0 || largeUnknownUploadsCount > 0
    }
}

public enum AgentAlertKind: String, Equatable, Sendable {
    case secretToUnknownHost
    case secretDetected
    case largeUploadToUnknownHost

    public var title: String {
        switch self {
        case .secretToUnknownHost: return "Secret sent to unknown host"
        case .secretDetected: return "Possible secret detected"
        case .largeUploadToUnknownHost: return "Large upload to unknown host"
        }
    }

    public var severity: SecretSeverity {
        switch self {
        case .secretToUnknownHost: return .high
        case .secretDetected: return .medium
        case .largeUploadToUnknownHost: return .medium
        }
    }
}

public struct AgentAlert: Identifiable, Equatable, Sendable {
    public let id: String
    public let logID: Int64?
    public let timestamp: Date
    public let appName: String
    public let host: String
    public let method: String
    public let path: String
    public let kind: AgentAlertKind
    public let detail: String

    public init(
        id: String,
        logID: Int64?,
        timestamp: Date,
        appName: String,
        host: String,
        method: String,
        path: String,
        kind: AgentAlertKind,
        detail: String
    ) {
        self.id = id
        self.logID = logID
        self.timestamp = timestamp
        self.appName = appName
        self.host = host
        self.method = method
        self.path = path
        self.kind = kind
        self.detail = detail
    }
}

public struct AgentMonitorReport: Equatable, Sendable {
    public let summaries: [AgentTrafficSummary]
    public let alerts: [AgentAlert]
    public let analyzedLogCount: Int

    public static let empty = AgentMonitorReport(summaries: [], alerts: [], analyzedLogCount: 0)
}

public enum AgentMonitorAnalyzer {
    public static let trackedAgents: [String] = ["Claude Code", "Codex", "Cursor"]
    public static let defaultLargeUploadBytes = 256 * 1024

    public static func analyze(
        logs: [LogEntry],
        policy: AllowedHostsPolicy,
        largeUploadThresholdBytes: Int = defaultLargeUploadBytes
    ) -> AgentMonitorReport {
        struct HostBucket {
            var requestCount = 0
            var bytesSent = 0
            var bytesReceived = 0
            var secretCount = 0
        }

        struct AppBucket {
            var requestCount = 0
            var bytesSent = 0
            var bytesReceived = 0
            var secretCount = 0
            var largeUnknownUploads = 0
            var hosts: [String: HostBucket] = [:]
        }

        var buckets: [String: AppBucket] = [:]
        for agent in trackedAgents {
            buckets[agent] = AppBucket()
        }

        var alerts: [AgentAlert] = []

        for log in logs {
            let rawApp = log.processName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let appName = rawApp.isEmpty ? "Unattributed" : AllowedHostsPolicy.canonicalAppName(rawApp)
            let isTracked = trackedAgents.contains(appName)
            let host = (log.host ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let displayHost = host.isEmpty ? "(unknown host)" : host
            let hostAllowed = isTracked ? policy.isAllowed(host: host, for: appName) : true
            let hasSecret = log.secretFindingsCount > 0 || !log.secretFindings.isEmpty
            let secretCount = max(log.secretFindingsCount, log.secretFindings.count)
            let isLargeUnknownUpload = !hostAllowed && log.requestSize >= largeUploadThresholdBytes

            // Include tracked agents always, and include other apps if they have secret findings or activity.
            guard isTracked || hasSecret || !rawApp.isEmpty else { continue }

            var appBucket = buckets[appName] ?? AppBucket()
            appBucket.requestCount += 1
            appBucket.bytesSent += max(log.requestSize, 0)
            appBucket.bytesReceived += max(log.responseSize, 0)
            appBucket.secretCount += secretCount
            if isLargeUnknownUpload {
                appBucket.largeUnknownUploads += 1
            }

            var hostBucket = appBucket.hosts[displayHost] ?? HostBucket()
            hostBucket.requestCount += 1
            hostBucket.bytesSent += max(log.requestSize, 0)
            hostBucket.bytesReceived += max(log.responseSize, 0)
            hostBucket.secretCount += secretCount
            appBucket.hosts[displayHost] = hostBucket
            buckets[appName] = appBucket

            let path = log.path ?? "/"
            if hasSecret {
                let ruleNames = Array(Set(log.secretFindings.map(\.ruleName))).sorted()
                let ruleSummary = ruleNames.isEmpty ? "\(secretCount) match(es)" : ruleNames.joined(separator: ", ")
                let kind: AgentAlertKind = hostAllowed ? .secretDetected : .secretToUnknownHost
                alerts.append(
                    AgentAlert(
                        id: "secret-\(log.id ?? 0)-\(log.timestamp.timeIntervalSince1970)",
                        logID: log.id,
                        timestamp: log.timestamp,
                        appName: appName,
                        host: displayHost,
                        method: log.method,
                        path: path,
                        kind: kind,
                        detail: ruleSummary
                    )
                )
            } else if isLargeUnknownUpload {
                let kb = max(1, log.requestSize / 1024)
                alerts.append(
                    AgentAlert(
                        id: "upload-\(log.id ?? 0)-\(log.timestamp.timeIntervalSince1970)",
                        logID: log.id,
                        timestamp: log.timestamp,
                        appName: appName,
                        host: displayHost,
                        method: log.method,
                        path: path,
                        kind: .largeUploadToUnknownHost,
                        detail: "\(kb) KB outbound request body"
                    )
                )
            }
        }

        let summaries: [AgentTrafficSummary] = buckets.compactMap { appName, bucket in
            let isTracked = trackedAgents.contains(appName)
            if !isTracked && bucket.secretCount == 0 && bucket.requestCount == 0 {
                return nil
            }
            let hostStats: [AgentHostStat] = bucket.hosts.map { host, hBucket in
                let allowed = isTracked ? policy.isAllowed(host: host, for: appName) : true
                return AgentHostStat(
                    host: host,
                    requestCount: hBucket.requestCount,
                    bytesSent: hBucket.bytesSent,
                    bytesReceived: hBucket.bytesReceived,
                    secretFindingsCount: hBucket.secretCount,
                    isAllowed: allowed
                )
            }
            .sorted { lhs, rhs in
                if lhs.isAllowed != rhs.isAllowed { return !lhs.isAllowed }
                if lhs.secretFindingsCount != rhs.secretFindingsCount { return lhs.secretFindingsCount > rhs.secretFindingsCount }
                return lhs.requestCount > rhs.requestCount
            }

            let unknownHosts = hostStats.filter { !$0.isAllowed }.count
            return AgentTrafficSummary(
                appName: appName,
                isTrackedAgent: isTracked,
                requestCount: bucket.requestCount,
                bytesSent: bucket.bytesSent,
                bytesReceived: bucket.bytesReceived,
                secretFindingsCount: bucket.secretCount,
                unknownHostCount: unknownHosts,
                largeUnknownUploadsCount: bucket.largeUnknownUploads,
                hosts: hostStats
            )
        }
        .sorted { lhs, rhs in
            if lhs.isTrackedAgent != rhs.isTrackedAgent { return lhs.isTrackedAgent }
            if lhs.secretFindingsCount != rhs.secretFindingsCount { return lhs.secretFindingsCount > rhs.secretFindingsCount }
            if lhs.unknownHostCount != rhs.unknownHostCount { return lhs.unknownHostCount > rhs.unknownHostCount }
            return lhs.appName < rhs.appName
        }

        let sortedAlerts = alerts.sorted { lhs, rhs in
            if lhs.kind.severity.sortRank != rhs.kind.severity.sortRank {
                return lhs.kind.severity.sortRank < rhs.kind.severity.sortRank
            }
            return lhs.timestamp > rhs.timestamp
        }

        return AgentMonitorReport(
            summaries: summaries,
            alerts: sortedAlerts,
            analyzedLogCount: logs.count
        )
    }
}
