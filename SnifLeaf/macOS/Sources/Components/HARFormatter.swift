//
//  HARFormatter.swift
//  SnifLeaf-macOS
//
//  Exports captured log entries to standard HAR 1.2 JSON format.
//

import Foundation
import SnifLeafDomain

enum HARFormatter {
    static func harJSONString(for logs: [SnifLeafDomain.LogEntry], appVersion: String = "1.0") throws -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let entries: [[String: Any]] = logs.map { log in
            let reqHeaders = parseHeaders(log.requestHeaders)
            let resHeaders = parseHeaders(log.responseHeaders)
            let queryItems = parseQueryParams(log.queryParams, url: log.url)
            let reqMime = headerValue("content-type", in: reqHeaders) ?? "application/octet-stream"
            let resMime = headerValue("content-type", in: resHeaders) ?? "application/octet-stream"
            let timeMs = max(0, log.latency * 1000.0)

            var requestDict: [String: Any] = [
                "method": log.method.uppercased(),
                "url": log.url,
                "httpVersion": "HTTP/1.1",
                "cookies": [] as [[String: Any]],
                "headers": reqHeaders.map { ["name": $0.name, "value": $0.value] },
                "queryString": queryItems.map { ["name": $0.name, "value": $0.value] },
                "headersSize": -1,
                "bodySize": max(log.requestSize, 0),
            ]
            if let reqBody = log.requestBodyContent, !reqBody.isEmpty {
                let text = String(data: reqBody, encoding: .utf8) ?? reqBody.base64EncodedString()
                requestDict["postData"] = [
                    "mimeType": reqMime,
                    "text": text,
                ]
            }

            var contentDict: [String: Any] = [
                "size": max(log.responseSize, 0),
                "mimeType": resMime,
            ]
            if let resBody = log.responseBodyContent, !resBody.isEmpty {
                if let text = String(data: resBody, encoding: .utf8) {
                    contentDict["text"] = text
                } else {
                    contentDict["text"] = resBody.base64EncodedString()
                    contentDict["encoding"] = "base64"
                }
            }

            let responseDict: [String: Any] = [
                "status": log.statusCode,
                "statusText": HTTPURLResponse.localizedString(forStatusCode: log.statusCode),
                "httpVersion": "HTTP/1.1",
                "cookies": [] as [[String: Any]],
                "headers": resHeaders.map { ["name": $0.name, "value": $0.value] },
                "content": contentDict,
                "redirectURL": headerValue("location", in: resHeaders) ?? "",
                "headersSize": -1,
                "bodySize": max(log.responseSize, 0),
            ]

            var entry: [String: Any] = [
                "startedDateTime": iso.string(from: log.timestamp),
                "time": timeMs,
                "request": requestDict,
                "response": responseDict,
                "cache": [:] as [String: Any],
                "timings": [
                    "send": 0,
                    "wait": timeMs,
                    "receive": 0,
                ],
            ]
            if let process = log.processName, !process.isEmpty {
                entry["comment"] = "Source app: \(process)"
            }
            return entry
        }

        let root: [String: Any] = [
            "log": [
                "version": "1.2",
                "creator": [
                    "name": "SnifLeaf",
                    "version": appVersion,
                ],
                "entries": entries,
            ],
        ]

        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private static func parseHeaders(_ jsonString: String?) -> [(name: String, value: String)] {
        guard let jsonString,
              let data = jsonString.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        return dict.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.map { key in
            (name: key, value: "\(dict[key] ?? "")")
        }
    }

    private static func headerValue(_ lowerName: String, in headers: [(name: String, value: String)]) -> String? {
        headers.first { $0.name.lowercased() == lowerName }?.value
    }

    private static func parseQueryParams(_ queryParams: String?, url: String) -> [(name: String, value: String)] {
        if let components = URLComponents(string: url), let items = components.queryItems, !items.isEmpty {
            return items.map { (name: $0.name, value: $0.value ?? "") }
        }
        guard let queryParams, !queryParams.isEmpty else { return [] }
        return queryParams.split(separator: "&").map { pair in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return (name: String(parts[0]), value: parts.count > 1 ? String(parts[1]) : "")
        }
    }
}
