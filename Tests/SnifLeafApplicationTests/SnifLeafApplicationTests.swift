//
//  SnifLeafApplicationTests.swift
//  SnifLeafApplicationTests
//

import XCTest
import SnifLeafDomain
@testable import SnifLeafApplication

private final class RecordingLogWriter: LogEntryWriter {
    var written: [LogEntry] = []
    var batchCalls = 0

    func append(_ log: LogEntry) async throws {
        written.append(log)
    }

    func appendBatch(_ logs: [LogEntry]) async throws {
        batchCalls += 1
        written.append(contentsOf: logs)
    }
}

final class SnifLeafApplicationTests: XCTestCase {

    private func makeLog(
        url: String = "https://example.com/other",
        host: String? = "example.com",
        path: String? = "/other",
        method: String = "GET",
        requestHeaders: String? = nil,
        responseHeaders: String? = nil
    ) -> LogEntry {
        LogEntry(
            timestamp: Date(),
            method: method,
            url: url,
            host: host,
            path: path,
            queryParams: nil,
            requestSize: 0,
            responseSize: 0,
            statusCode: 200,
            latency: 0,
            requestHeaders: requestHeaders,
            responseHeaders: responseHeaders,
            requestBodyContent: nil,
            responseBodyContent: nil,
            trafficCategory: .unknown
        )
    }

    func testTrafficCategorizationPolicy_video() {
        let policy = TrafficCategorizationPolicy()
        let log = makeLog(url: "https://example.com/video/stream", path: "/video/stream")
        XCTAssertEqual(policy.category(for: log), .videoStreaming)
    }

    func testTrafficCategorizationPolicy_others() {
        let policy = TrafficCategorizationPolicy()
        let log = makeLog(url: "https://example.com/other", path: "/other")
        XCTAssertEqual(policy.category(for: log), .others)
    }

    func testTrafficCategorizationPolicy_genericRules() {
        let policy = TrafficCategorizationPolicy()
        XCTAssertEqual(policy.category(for: makeLog(url: "https://api.app.dev/graphql", host: "api.app.dev", path: "/graphql")), .graphql)
        XCTAssertEqual(policy.category(for: makeLog(url: "https://app.dev/oauth/token", host: "app.dev", path: "/oauth/token")), .auth)
        XCTAssertEqual(policy.category(for: makeLog(url: "https://analytics.app.dev/ping", host: "analytics.app.dev", path: "/ping")), .analytics)
        XCTAssertEqual(policy.category(for: makeLog(url: "https://app.dev/items", host: "app.dev", path: "/items", responseHeaders: "{\"Content-Type\":\"application/json; charset=utf-8\"}")), .api)
    }

    func testTrafficCategorizationPolicy_customJSONRules() throws {
        let json = """
        [
          { "name": "Custom payments", "pathContains": "/checkout", "category": "Shopping" }
        ]
        """
        let rules = try TrafficCategorizationPolicy.decodeRules(from: Data(json.utf8))
        let policy = TrafficCategorizationPolicy(rules: rules)
        XCTAssertEqual(policy.category(for: makeLog(url: "https://shop.dev/checkout", path: "/checkout")), .shopping)
        XCTAssertEqual(policy.category(for: makeLog(url: "https://shop.dev/home", path: "/home")), .others)
    }

    func testHeaderRedactionPolicy_redactsSensitiveHeaders() throws {
        let policy = HeaderRedactionPolicy(isEnabled: { true })
        let reqHeaders = "{\"Authorization\":\"Bearer secret-token\",\"Cookie\":\"sid=abc\",\"X-Trace\":\"123\"}"
        let resHeaders = "{\"Set-Cookie\":\"sid=xyz; HttpOnly\",\"Content-Type\":\"application/json\"}"
        let log = makeLog(requestHeaders: reqHeaders, responseHeaders: resHeaders)

        let redacted = policy.apply(to: log)

        let reqDict = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(redacted.requestHeaders).utf8)) as? [String: String])
        XCTAssertEqual(reqDict["Authorization"], "[redacted]")
        XCTAssertEqual(reqDict["Cookie"], "[redacted]")
        XCTAssertEqual(reqDict["X-Trace"], "123")

        let resDict = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(redacted.responseHeaders).utf8)) as? [String: String])
        XCTAssertEqual(resDict["Set-Cookie"], "[redacted]")
        XCTAssertEqual(resDict["Content-Type"], "application/json")
    }

    func testHeaderRedactionPolicy_disabledKeepsOriginal() {
        let policy = HeaderRedactionPolicy(isEnabled: { false })
        let reqHeaders = "{\"Authorization\":\"Bearer secret-token\"}"
        let log = makeLog(requestHeaders: reqHeaders)
        XCTAssertEqual(policy.apply(to: log).requestHeaders, reqHeaders)
    }

    func testCategorizeAndStoreBatchAppliesRedactionAndCategory() async throws {
        let writer = RecordingLogWriter()
        let useCase = CategorizeAndStoreLogUseCaseImpl(
            writer: writer,
            policy: TrafficCategorizationPolicy(),
            redactionPolicy: HeaderRedactionPolicy(isEnabled: { true })
        )
        let log = makeLog(
            url: "https://api.example.com/v1/users",
            host: "api.example.com",
            path: "/v1/users",
            requestHeaders: "{\"authorization\":\"Bearer topsecret\"}"
        )

        try await useCase.executeBatch([log])

        XCTAssertEqual(writer.batchCalls, 1)
        XCTAssertEqual(writer.written.count, 1)
        XCTAssertEqual(writer.written[0].trafficCategory, .api)
        XCTAssertTrue(writer.written[0].requestHeaders?.contains("[redacted]") == true)
        XCTAssertFalse(writer.written[0].requestHeaders?.contains("topsecret") == true)
    }

    func testHeaderRedactionPreservesProcessAttribution() {
        let policy = HeaderRedactionPolicy(isEnabled: { true })
        let entry = LogEntry(
            timestamp: Date(),
            method: "POST",
            url: "https://api.openai.com/v1/responses",
            host: "api.openai.com",
            path: "/v1/responses",
            queryParams: nil,
            requestSize: 12,
            responseSize: 34,
            statusCode: 200,
            latency: 0.1,
            requestHeaders: "{\"Authorization\":\"Bearer secret\"}",
            responseHeaders: "{}",
            requestBodyContent: nil,
            responseBodyContent: nil,
            trafficCategory: .unknown,
            processName: "Codex CLI",
            processId: 9001
        )

        let redacted = policy.apply(to: entry)
        XCTAssertEqual(redacted.processName, "Codex CLI")
        XCTAssertEqual(redacted.processId, 9001)
        XCTAssertTrue(redacted.requestHeaders?.contains("[redacted]") == true)
    }
}
