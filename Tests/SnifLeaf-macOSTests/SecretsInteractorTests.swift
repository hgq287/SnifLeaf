//
//  SecretsInteractorTests.swift
//  SnifLeaf-macOSTests
//

import XCTest
import SnifLeafDomain
import SnifLeafApplication
import SnifLeafRustCore

@MainActor
final class SecretsInteractorTests: XCTestCase {

    func testPreviewMaskingMasksSampleSecret() throws {
        let store = try RustLogStore.inMemory()
        let scanner = SecretScanner()
        let policy = SecretRedactionPolicy(scanner: scanner, isEnabled: { true })
        let interactor = SecretsInteractor(repository: store, scanner: scanner, redactionPolicy: policy)

        let sample = "Authorization: Bearer sk-ant-api03-SAMPLEKEYVALUE1234567890ABCDEF"
        let preview = interactor.previewMasking(sampleText: sample, location: .requestHeader)
        XCTAssertFalse(preview.findings.isEmpty)
        XCTAssertTrue(preview.after.contains("[redacted"))
        XCTAssertFalse(preview.after.contains("SAMPLEKEYVALUE1234567890ABCDEF"))
    }

    func testMaskEarlierRequestsAndUndo() async throws {
        let store = try RustLogStore.inMemory()
        let rawToken = "sk-ant-api03-TESTOLDREQUEST1234567890ABCDEF"
        let unmasked = LogEntry(
            timestamp: Date(),
            method: "POST",
            url: "https://api.anthropic.com/v1/messages",
            host: "api.anthropic.com",
            path: "/v1/messages",
            queryParams: nil,
            requestSize: 80,
            responseSize: 40,
            statusCode: 200,
            latency: 0.2,
            requestHeaders: "{\"x-api-key\":\"\(rawToken)\"}",
            responseHeaders: nil,
            requestBodyContent: Data(#"{"hello":"world"}"#.utf8),
            responseBodyContent: nil,
            trafficCategory: .api,
            processName: "curl",
            processId: 10
        )
        try await store.insert(unmasked)

        let scanner = SecretScanner()
        let policy = SecretRedactionPolicy(scanner: scanner, isEnabled: { true })
        let interactor = SecretsInteractor(repository: store, scanner: scanner, redactionPolicy: policy)

        await interactor.prepareMaskEarlierRequests()
        XCTAssertEqual(interactor.previewItems.count, 1)

        await interactor.applyMaskEarlierRequests()
        XCTAssertTrue(interactor.canUndoLastMasking)

        let afterMask = try await store.fetchLogs(limit: 10, offset: 0, searchText: "", host: nil, filter: .none, sort: .newestFirst)
        XCTAssertEqual(afterMask.count, 1)
        XCTAssertEqual(afterMask.first?.secretFindingsCount, 1)
        XCTAssertFalse(afterMask.first?.requestHeaders?.contains(rawToken) ?? true)

        await interactor.undoLastMasking()
        XCTAssertFalse(interactor.canUndoLastMasking)
        let afterUndo = try await store.fetchLogs(limit: 10, offset: 0, searchText: "", host: nil, filter: .none, sort: .newestFirst)
        XCTAssertEqual(afterUndo.first?.requestHeaders, "{\"x-api-key\":\"\(rawToken)\"}")
    }
}
