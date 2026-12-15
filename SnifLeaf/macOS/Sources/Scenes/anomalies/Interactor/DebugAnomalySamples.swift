//
//  DebugAnomalySamples.swift
//  SnifLeaf-macOS
//
//  Debug builds only. Gives the AI Anomaly Detection screen made-up results so the
//  table can be checked without real anomalies in the database. Nothing is read
//  from or written to the database while this is on.
//

#if DEBUG
import Foundation
import SnifLeafDomain

enum DebugAnomalySamples {
    /// Set this environment variable to the number of flagged requests to show, for example
    /// SNIFLEAF_FAKE_ANOMALIES=12. Any value that is not a positive number uses 12.
    static let environmentKey = "SNIFLEAF_FAKE_ANOMALIES"
    /// Normal requests mixed in, so the "usual" latency for each host has something to work from.
    static let normalCount = 200

    /// The flagged and analyzed requests to show, or nil when the variable is not set.
    static func makeIfRequested(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> (flagged: [LogEntry], analyzed: [LogEntry])? {
        guard let value = environment[environmentKey] else { return nil }
        let flaggedCount = Int(value).flatMap { $0 > 0 ? $0 : nil } ?? 12
        print("DebugAnomalySamples: showing \(flaggedCount) made-up anomalies. Nothing is saved.")

        let normal = (0..<normalCount).map { makeLog(number: $0, flagged: false) }
        let flagged = (0..<flaggedCount).map { makeLog(number: normalCount + $0, flagged: true) }
        return (flagged, normal + flagged)
    }

    private static let hosts = ["api.fake.test", "cdn.fake.test", "auth.fake.test", "a-very-long-host-name-for-layout-checks.fake.test"]

    // Negative ids can never clash with real rows, whose ids start at 1.
    private static func makeLog(number: Int, flagged: Bool) -> LogEntry {
        let host = hosts[number % hosts.count]
        let methods = ["GET", "POST", "PUT", "DELETE"]
        let path = number % 7 == 0
            ? "/v1/reports/export/\(number)/with/a/rather/long/path/for/truncation"
            : "/v1/items/\(number)"
        let status = flagged ? (number % 3 == 0 ? 503 : 200) : 200
        let latency = flagged ? 0.9 + Double(number % 5) * 0.8 : 0.06 + Double(number % 10) * 0.012
        return LogEntry(
            id: -Int64(number + 1),
            timestamp: Date().addingTimeInterval(-Double(number)),
            method: methods[number % methods.count],
            url: "https://\(host)\(path)",
            host: host,
            path: path,
            queryParams: nil,
            requestSize: 120,
            responseSize: flagged ? 48_000 : 2_000,
            statusCode: status,
            latency: latency,
            requestHeaders: nil,
            responseHeaders: nil,
            requestBodyContent: nil,
            responseBodyContent: nil,
            trafficCategory: .others
        )
    }
}
#endif
