//
//  RuleCatalogAndStage5Tests.swift
//  SnifLeafApplicationTests
//

import XCTest
@testable import SnifLeafApplication
import SnifLeafDomain

private final class CapturingLogWriter: LogEntryWriter {
    var saved: [LogEntry] = []

    func append(_ log: LogEntry) async throws {
        saved.append(log)
    }

    func appendBatch(_ logs: [LogEntry]) async throws {
        saved.append(contentsOf: logs)
    }
}

final class RuleCatalogAndStage5Tests: XCTestCase {
    func testBundledCategoryRulesLoadAndCategorize() {
        let rules = TrafficCategorizationPolicy.bundledOrDefaultRules()
        XCTAssertGreaterThanOrEqual(rules.count, 10)
        let policy = TrafficCategorizationPolicy(rules: rules)
        let log = makeLog(url: "https://api.example.com/graphql", path: "/graphql")
        XCTAssertEqual(policy.category(for: log), .graphql)
    }

    func testBundledSecretRulesValidateAllPositiveAndNegativeExamples() throws {
        let rules = SecretRuleCatalog.bundledOrDefaultRules()
        XCTAssertGreaterThanOrEqual(rules.count, 10)

        for rule in rules {
            XCTAssertFalse(rule.id.isEmpty, "Rule id must not be empty")
            XCTAssertFalse(rule.name.isEmpty, "Rule name must not be empty")
            XCTAssertFalse(rule.placeholder.isEmpty, "Rule placeholder must not be empty")

            let regex = try NSRegularExpression(pattern: rule.pattern, options: [])
            for positive in rule.positiveExamples {
                let range = NSRange(location: 0, length: (positive as NSString).length)
                let match = regex.firstMatch(in: positive, options: [], range: range)
                XCTAssertNotNil(match, "Rule \(rule.id) failed to match positive example: \(positive)")
            }
            for negative in rule.negativeExamples {
                let range = NSRange(location: 0, length: (negative as NSString).length)
                let match = regex.firstMatch(in: negative, options: [], range: range)
                XCTAssertNil(match, "Rule \(rule.id) falsely matched negative example: \(negative)")
            }
        }
    }

    func testSecretScannerRedactsAndNeverReturnsRawSecretInFinding() {
        let fakeKey = "sk-ant-api03-TESTEXAMPLE00000000000000000000000000"
        let scanner = SecretScanner(rules: SecretRuleCatalog.bundledOrDefaultRules())
        let body = "{\"token\": \"\(fakeKey)\"}"
        let result = scanner.scan(text: body, location: .requestBody)

        XCTAssertEqual(result.findings.count, 1)
        XCTAssertEqual(result.findings.first?.ruleId, "anthropic-api-key")
        XCTAssertFalse(result.redactedText.contains(fakeKey))
        XCTAssertTrue(result.redactedText.contains("[redacted:anthropic-api-key]"))
        XCTAssertFalse(result.findings.first?.maskedPreview.contains(fakeKey) ?? true)
    }

    func testCategorizeAndStoreRedactsSecretsBeforeWriting() async throws {
        let fakePAT = "ghp_000000000000000000000000000000000000"
        let writer = CapturingLogWriter()
        let useCase = CategorizeAndStoreLogUseCaseImpl(
            writer: writer,
            policy: TrafficCategorizationPolicy(),
            redactionPolicy: HeaderRedactionPolicy(isEnabled: { true }),
            secretRedactionPolicy: SecretRedactionPolicy(isEnabled: { true })
        )

        let log = makeLog(
            url: "https://api.example.com/v1/submit",
            requestHeaders: "{\"Authorization\": \"Bearer secret\", \"X-Custom\": \"ok\"}",
            requestBody: Data("{\"gh\": \"\(fakePAT)\"}".utf8)
        )

        try await useCase.execute(log)
        XCTAssertEqual(writer.saved.count, 1)
        let stored = try XCTUnwrap(writer.saved.first)
        XCTAssertEqual(stored.secretFindingsCount, 1)
        XCTAssertEqual(stored.secretFindings.first?.ruleId, "github-classic-pat")

        let storedBody = String(data: stored.requestBodyContent ?? Data(), encoding: .utf8) ?? ""
        XCTAssertFalse(storedBody.contains(fakePAT))
        XCTAssertTrue(storedBody.contains("[redacted:github-token]"))
    }

    func testAllowedHostsPolicyPersistenceAndCanonicalNames() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fileURL = tempDir.appendingPathComponent("allowed-hosts.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var policy = AllowedHostsPolicy()
        XCTAssertTrue(policy.isAllowed(host: "api.anthropic.com", for: "claude"))
        XCTAssertFalse(policy.isAllowed(host: "unknown.example.org", for: "Claude Code"))

        policy.allow(host: "unknown.example.org", for: "Claude Code")
        try policy.save(to: fileURL)

        let reloaded = AllowedHostsPolicy.load(from: fileURL)
        XCTAssertTrue(reloaded.isAllowed(host: "unknown.example.org", for: "Claude Code"))
    }

    func testAgentMonitorAnalyzerFlagsUnknownHostSecretsAndLargeUploads() {
        let policy = AllowedHostsPolicy()
        let finding = SecretFinding(
            ruleId: "openai-api-key",
            ruleName: "OpenAI API Key",
            severity: .high,
            location: .requestBody,
            maskedPreview: "sk-p...0000"
        )
        let secretLog = makeLog(
            id: 10,
            host: "evil.example.net",
            processName: "Claude Code",
            secretFindings: [finding]
        )
        let largeUploadLog = makeLog(
            id: 11,
            host: "pastebin.example.net",
            requestSize: 400_000,
            processName: "Cursor Helper (Plugin)"
        )

        let report = AgentMonitorAnalyzer.analyze(logs: [secretLog, largeUploadLog], policy: policy)
        XCTAssertEqual(report.alerts.count, 2)
        XCTAssertEqual(report.alerts.first?.kind, .secretToUnknownHost)
        XCTAssertEqual(report.alerts.first?.logID, 10)
        XCTAssertTrue(report.alerts.contains { $0.kind == .largeUploadToUnknownHost && $0.appName == "Cursor" })
    }

    private func makeLog(
        id: Int64? = 1,
        url: String = "https://api.example.com/v1/items",
        host: String = "api.example.com",
        path: String = "/v1/items",
        requestSize: Int = 64,
        requestHeaders: String? = nil,
        requestBody: Data? = nil,
        processName: String? = "Claude Code",
        secretFindings: [SecretFinding] = []
    ) -> LogEntry {
        LogEntry(
            id: id,
            timestamp: Date(),
            method: "POST",
            url: url,
            host: host,
            path: path,
            queryParams: nil,
            requestSize: requestSize,
            responseSize: 128,
            statusCode: 200,
            latency: 0.1,
            requestHeaders: requestHeaders,
            responseHeaders: "{\"Content-Type\": \"application/json\"}",
            requestBodyContent: requestBody,
            responseBodyContent: nil,
            trafficCategory: .unknown,
            processName: processName,
            secretFindings: secretFindings
        )
    }
}
