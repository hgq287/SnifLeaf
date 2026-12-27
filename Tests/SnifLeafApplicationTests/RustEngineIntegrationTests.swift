//
//  RustEngineIntegrationTests.swift
//  SnifLeafApplicationTests
//

import XCTest
import SnifLeafDomain
import SnifLeafRustCore
@testable import SnifLeafApplication

final class RustEngineIntegrationTests: XCTestCase {
    func testCoreVersionIsReported() {
        XCTAssertEqual(RustTrafficEngine.coreVersion, "0.1.0")
    }

    func testRustEnginePrepareLogPipelineRedactsAndCategorizes() throws {
        let engine = try RustTrafficEngine()
        let fakeToken = "sk-ant-api03-TESTEXAMPLE00000000000000000000000000"
        let entry = LogEntry(
            timestamp: Date(timeIntervalSince1970: 1_766_800_000),
            method: "POST",
            url: "https://api.anthropic.com/graphql",
            host: "api.anthropic.com",
            path: "/graphql",
            queryParams: nil,
            requestSize: 128,
            responseSize: 256,
            statusCode: 200,
            latency: 0.042,
            requestHeaders: #"{"Authorization":"Bearer secret","Content-Type":"application/json"}"#,
            responseHeaders: #"{"Content-Type":"application/json"}"#,
            requestBodyContent: Data("{\"api_key\":\"\(fakeToken)\"}".utf8),
            responseBodyContent: Data(#"{"ok":true}"#.utf8),
            trafficCategory: .unknown,
            processName: "Claude Code",
            processId: 9001
        )

        let prepared = try engine.prepareLog(entry, redactSecrets: true, redactHeaders: true)
        XCTAssertEqual(prepared.trafficCategory, .graphql)
        XCTAssertGreaterThanOrEqual(prepared.secretFindingsCount, 1)
        XCTAssertFalse(prepared.requestHeaders?.contains("Bearer secret") ?? false)
        let bodyText = prepared.requestBodyContent.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertFalse(bodyText.contains(fakeToken))
        XCTAssertTrue(bodyText.contains("[redacted:anthropic-api-key]"))
    }
}
