//
//  Stage3And4SharedTests.swift
//  SharedTests
//

import XCTest
@testable import Shared
import SnifLeafDomain

final class Stage3And4SharedTests: XCTestCase {
    func testBundledAppPresetsLoadWithAllowedHosts() {
        let presets = AppPresetCatalog.bundledOrFallback()
        XCTAssertGreaterThanOrEqual(presets.count, 3)
        let ids = Set(presets.map(\.id))
        XCTAssertTrue(ids.contains("cursor"))
        XCTAssertTrue(ids.contains("claude-code"))
        XCTAssertTrue(ids.contains("codex"))

        let claude = presets.first(where: { $0.id == "claude-code" })
        XCTAssertTrue(claude?.defaultAllowedHosts.contains("api.anthropic.com") ?? false)
    }

    func testReplayDraftStripsHopByHopHeadersAndFlagsRedacted() throws {
        let log = LogEntry(
            timestamp: Date(),
            method: "post",
            url: "https://api.example.com/v1/echo",
            host: "api.example.com",
            path: "/v1/echo",
            queryParams: nil,
            requestSize: 15,
            responseSize: 15,
            statusCode: 200,
            latency: 0.1,
            requestHeaders: "{\"Host\": \"api.example.com\", \"Content-Length\": \"15\", \"Proxy-Authorization\": \"Basic abc\", \"Authorization\": \"[redacted]\", \"Content-Type\": \"application/json\"}",
            responseHeaders: nil,
            requestBodyContent: Data("{\"ok\":true}".utf8),
            responseBodyContent: nil,
            trafficCategory: .api,
            processName: "Cursor"
        )

        let draft = ReplayRequestDraft(from: log)
        XCTAssertEqual(draft.method, "POST")
        XCTAssertTrue(draft.hadRedactedHeaders)
        let names = Set(draft.headers.map { $0.name.lowercased() })
        XCTAssertFalse(names.contains("host"))
        XCTAssertFalse(names.contains("content-length"))
        XCTAssertFalse(names.contains("proxy-authorization"))
        XCTAssertTrue(names.contains("content-type"))

        let service = RequestReplayService()
        let urlRequest = try service.buildURLRequest(from: draft)
        XCTAssertEqual(urlRequest.httpMethod, "POST")
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(urlRequest.httpBody, Data("{\"ok\":true}".utf8))
    }

    func testReplayServiceExecutesWithMockTransportAndConvertsToLogEntry() async throws {
        let service = RequestReplayService { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 201,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (Data("{\"created\":true}".utf8), response)
        }

        let draft = ReplayRequestDraft(
            method: "POST",
            urlString: "https://api.example.com/v1/items",
            headers: [ReplayHeaderItem(name: "Content-Type", value: "application/json")],
            bodyText: "{\"name\":\"leaf\"}"
        )

        let result = try await service.send(draft)
        XCTAssertEqual(result.statusCode, 201)
        XCTAssertEqual(result.responseSize, 16)

        let entry = result.toLogEntry(draft: draft)
        XCTAssertEqual(entry.statusCode, 201)
        XCTAssertEqual(entry.host, "api.example.com")
        XCTAssertEqual(entry.processName, "SnifLeaf Replay")
    }
}
