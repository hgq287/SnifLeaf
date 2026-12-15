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
        let sample = Sample.allCases[(number - 1) % Sample.allCases.count]
        let path = "/fake-live/\(number)/\(sample.rawValue)"
        let query = sample.query
        return LogEntry(
            id: -Int64(number),
            timestamp: Date(),
            method: method,
            url: "https://fake-live.test\(path)" + (query.isEmpty ? "" : "?" + query.map { "\($0.0)=\($0.1)" }.joined(separator: "&")),
            host: "fake-live.test",
            path: path,
            queryParams: query.isEmpty ? nil : jsonObject(query),
            requestSize: sample.requestBody?.count ?? 0,
            responseSize: sample.responseBody?.count ?? 0,
            statusCode: status,
            latency: [0.05, 0.42, 1.6][number % 3],
            requestHeaders: sample.requestHeaders,
            responseHeaders: sample.responseHeaders,
            requestBodyContent: sample.requestBody,
            responseBodyContent: sample.responseBody,
            trafficCategory: .others
        )
    }

    /// The kinds of bodies and headers the feed takes turns sending, so the inspector
    /// can be checked against each of them.
    enum Sample: String, CaseIterable {
        case json, postJSON, binary, plainText, hugeJSON, empty

        var query: [(String, String)] {
            switch self {
            case .json: return [("page", "2"), ("sort", "name")]
            case .postJSON: return [("dry_run", "true")]
            default: return []
            }
        }

        var requestHeaders: String? {
            switch self {
            case .postJSON:
                return DebugLiveLogFeed.jsonObject([("Host", "fake-live.test"), ("Content-Type", "application/json"), ("Accept", "*/*")])
            case .plainText: return nil
            case .empty: return "{}"
            default:
                return DebugLiveLogFeed.jsonObject([("Host", "fake-live.test"), ("User-Agent", "SnifLeafDebug/1.0"), ("Accept", "*/*")])
            }
        }

        var responseHeaders: String? {
            switch self {
            case .json, .postJSON, .hugeJSON:
                return DebugLiveLogFeed.jsonObject([("Content-Type", "application/json; charset=utf-8"), ("Cache-Control", "no-store")])
            case .binary: return DebugLiveLogFeed.jsonObject([("Content-Type", "image/png")])
            case .plainText: return nil
            case .empty: return "{}"
            }
        }

        var requestBody: Data? {
            guard self == .postJSON else { return nil }
            return Data(#"{"name":"Leaf","tags":["a","b"],"active":true,"note":"quote \" and slash \\"}"#.utf8)
        }

        var responseBody: Data? {
            switch self {
            case .json:
                return Data(#"{"zeta":1,"alpha":{"nested":[1,2.50,{"deep":null}],"empty":{},"list":[]},"text":"xin chào"}"#.utf8)
            case .postJSON:
                return Data(#"{"id":42,"created":true}"#.utf8)
            case .binary:
                // A PNG signature followed by zero bytes.
                return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + Array(repeating: 0, count: 2_040))
            case .plainText:
                return Data("Plain text that is not JSON.\nSecond line.".utf8)
            case .hugeJSON:
                let items = (0..<20_000).map { #"{"index":\#($0),"label":"item \#($0)","ok":true}"# }
                return Data(("[" + items.joined(separator: ",") + "]").utf8)
            case .empty:
                return nil
            }
        }
    }

    /// Writes pairs as a JSON object in the given order, like the proxy stores headers.
    fileprivate static func jsonObject(_ pairs: [(String, String)]) -> String {
        "{" + pairs.map { "\"\($0.0)\": \"\($0.1)\"" }.joined(separator: ", ") + "}"
    }
}
#endif
