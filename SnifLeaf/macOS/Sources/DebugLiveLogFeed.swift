//
//  DebugLiveLogFeed.swift
//  SnifLeaf-macOS
//
//  Debug builds only. Sends made-up logs to the live log stream so the
//  "N new requests" banner and the reading position code can be tried without
//  running the proxy. The logs are never written to the database: they only go to
//  the in-memory stream, and they are gone after the next reload or relaunch.
//

#if DEBUG
import Foundation
import Combine
import SnifLeafDomain

enum DebugLiveLogFeed {
    /// Set this environment variable to the number of seconds between fake logs, for example
    /// SNIFLEAF_FAKE_LIVE_LOGS=2. Any value that is not a positive number uses 2 seconds.
    static let environmentKey = "SNIFLEAF_FAKE_LIVE_LOGS"
    /// The feed stops after this many logs, so a forgotten setting does not run forever.
    static let maximumCount = 500

    /// Starts the feed when the environment variable is set. Returns nil otherwise.
    static func startIfRequested(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        sending subject: PassthroughSubject<LogEntry, Never>
    ) -> AnyCancellable? {
        guard let value = environment[environmentKey] else { return nil }
        let seconds = Double(value).flatMap { $0 > 0 ? $0 : nil } ?? 2
        print("DebugLiveLogFeed: sending a fake log every \(seconds) s. Nothing is saved.")

        var sent = 0
        return Timer.publish(every: seconds, on: .main, in: .common)
            .autoconnect()
            .prefix(maximumCount)
            .sink { _ in
                sent += 1
                subject.send(makeLog(number: sent))
            }
    }

    // Negative ids can never clash with real rows, whose ids start at 1.
    static func makeLog(number: Int) -> LogEntry {
        let methods = ["GET", "POST", "GET", "DELETE", "PUT", "GET"]
        let statuses = [200, 201, 404, 200, 500, 302]
        let method = methods[(number - 1) % methods.count]
        let status = statuses[(number - 1) % statuses.count]
        let path = "/fake-live/\(number)"
        return LogEntry(
            id: -Int64(number),
            timestamp: Date(),
            method: method,
            url: "https://fake-live.test\(path)",
            host: "fake-live.test",
            path: path,
            queryParams: nil,
            requestSize: 0,
            responseSize: 128,
            statusCode: status,
            latency: 0.05,
            requestHeaders: nil,
            responseHeaders: nil,
            requestBodyContent: nil,
            responseBodyContent: nil,
            trafficCategory: .others
        )
    }
}
#endif
