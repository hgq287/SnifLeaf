//
//  Stage4InspectorToolsTests.swift
//  SnifLeaf-macOSTests
//

import XCTest
import Combine
import SnifLeafDomain
import SnifLeafApplication
import SnifLeafCore
import Shared

final class Stage4InspectorToolsTests: XCTestCase {
    func testBodyPreviewFormFieldsAndJSONSummaryAndDownloadName() {
        let form = BodyPreview.make(
            data: Data("name=Snif+Leaf&tag=http%2F2".utf8),
            contentType: "application/x-www-form-urlencoded; charset=utf-8"
        )
        XCTAssertTrue(form.hasFormFields)
        XCTAssertEqual(form.formFields.count, 2)
        XCTAssertEqual(form.formFields[0].name, "name")
        XCTAssertEqual(form.formFields[0].value, "Snif Leaf")
        XCTAssertEqual(form.formFields[1].value, "http/2")

        let json = BodyPreview.make(
            data: Data("{\"a\":1,\"b\":2,\"c\":3}".utf8),
            contentType: "application/json"
        )
        XCTAssertEqual(json.jsonSummary, "3 keys")

        let img = BodyPreview.make(data: Data([0x89, 0x50, 0x4E, 0x47]), contentType: "image/png")
        XCTAssertTrue(img.isImage)

        let fileName = BodyDownloadHelper.suggestedFileName(
            urlString: "https://api.example.com/v1/users",
            contentType: "application/json; charset=utf-8",
            isRequest: false
        )
        XCTAssertEqual(fileName, "users-response.json")
    }

    func testHARFormatterProducesValidHAR12JSON() throws {
        let entry = makeLog(id: 1, statusCode: 200, responseBody: "{\"ok\":true}")
        let harString = try HARFormatter.harJSONString(for: [entry], appVersion: "1.2")
        let data = try XCTUnwrap(harString.data(using: .utf8))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let logObj = try XCTUnwrap(root["log"] as? [String: Any])

        XCTAssertEqual(logObj["version"] as? String, "1.2")
        let creator = try XCTUnwrap(logObj["creator"] as? [String: Any])
        XCTAssertEqual(creator["name"] as? String, "SnifLeaf")
        let entries = try XCTUnwrap(logObj["entries"] as? [[String: Any]])
        XCTAssertEqual(entries.count, 1)
    }

    func testSessionArchiveRoundTripAndStripsIDsOnImport() throws {
        let logs = [makeLog(id: 7, statusCode: 200, responseBody: "{\"v\":1}")]
        let encoded = try SessionArchiveService.encode(logs, appVersion: "1.2")
        let decoded = try SessionArchiveService.decode(from: encoded)
        XCTAssertEqual(decoded.entries.count, 1)
        XCTAssertEqual(decoded.entries.first?.id, 7)

        let prepared = SessionArchiveService.preparedForImport(decoded.entries)
        XCTAssertNil(prepared.first?.id)
    }

    func testRequestDiffEngineComparesStatusHeadersAndJSONBodies() {
        let left = makeLog(
            id: 1,
            statusCode: 200,
            latency: 0.10,
            responseHeaders: "{\"Content-Type\": \"application/json\", \"X-Version\": \"1\"}",
            responseBody: "{\"status\":\"ok\",\"count\":1}"
        )
        let right = makeLog(
            id: 2,
            statusCode: 201,
            latency: 0.25,
            responseHeaders: "{\"Content-Type\": \"application/json\", \"X-Version\": \"2\", \"X-New\": \"yes\"}",
            responseBody: "{\"status\":\"ok\",\"count\":2}"
        )

        let diff = RequestDiffEngine.compare(left: left, right: right)
        XCTAssertEqual(diff.leftStatus, 200)
        XCTAssertEqual(diff.rightStatus, 201)
        XCTAssertEqual(diff.latencyDeltaSeconds, 0.15, accuracy: 0.0001)
        XCTAssertTrue(diff.responseHeaderDiffs.contains { $0.name == "X-Version" && $0.kind == .changed })
        XCTAssertTrue(diff.responseHeaderDiffs.contains { $0.name == "X-New" && $0.kind == .added })
        XCTAssertTrue(diff.responseBodyDiff.contains { $0.kind == .removed && $0.text.contains("\"count\": 1") })
        XCTAssertTrue(diff.responseBodyDiff.contains { $0.kind == .added && $0.text.contains("\"count\": 2") })
    }

    private func makeLog(
        id: Int64,
        statusCode: Int,
        latency: Double = 0.1,
        responseHeaders: String = "{\"Content-Type\": \"application/json\"}",
        responseBody: String = "{}"
    ) -> SnifLeafDomain.LogEntry {
        SnifLeafDomain.LogEntry(
            id: id,
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            method: "POST",
            url: "https://api.example.com/v1/test?page=1",
            host: "api.example.com",
            path: "/v1/test",
            queryParams: "page=1",
            requestSize: 12,
            responseSize: responseBody.utf8.count,
            statusCode: statusCode,
            latency: latency,
            requestHeaders: "{\"Content-Type\": \"application/json\"}",
            responseHeaders: responseHeaders,
            requestBodyContent: Data("{\"q\":\"hi\"}".utf8),
            responseBodyContent: Data(responseBody.utf8),
            trafficCategory: .api,
            processName: "Claude Code"
        )
    }

    @MainActor
    func testProcessNameFlowsEndToEndIntoLogListInteractor() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("e2e-attribution.sqlite3")
        GRDBManager.shared.openDatabase(databaseURL: dbURL)
        XCTAssertNil(GRDBManager.shared.migrateDatabase())

        let repo = GRDBLogEntryRepository(manager: GRDBManager.shared)
        let subject = PassthroughSubject<SnifLeafDomain.LogEntry, Never>()
        repo.onLogInserted = { subject.send($0) }

        let useCase = CategorizeAndStoreLogUseCaseImpl(
            writer: repo,
            policy: TrafficCategorizationPolicy(),
            redactionPolicy: HeaderRedactionPolicy(isEnabled: { true }),
            secretRedactionPolicy: SecretRedactionPolicy(scanner: SecretScanner(rules: SecretRuleCatalog.load()), isEnabled: { true })
        )
        let processor = LogProcessor(categorizeAndStore: useCase)
        let manager = MitmProcessManager(logProcessor: processor, listenPort: 18097, portProbe: { _, _ in false })
        let fetchUseCase = FetchPaginatedLogsUseCaseImpl(repository: repo)
        let interactor = LogListInteractor(
            fetchPaginatedLogs: fetchUseCase,
            logRepository: repo,
            newLogPublisher: subject.eraseToAnyPublisher()
        )

        // Wait briefly for initial empty load to finish.
        try await Task.sleep(nanoseconds: 100_000_000)

        let payload: [String: Any] = [
            "id": NSNull(),
            "timestamp": 1798090900,
            "method": "GET",
            "url": "http://127.0.0.1:18080/v1/cli",
            "host": "127.0.0.1:18080",
            "path": "/v1/cli",
            "queryParams": NSNull(),
            "requestSize": 0,
            "responseSize": 12,
            "statusCode": 200,
            "latency": 0.03,
            "requestHeaders": "{}",
            "responseHeaders": "{\"Content-Type\":\"application/json\"}",
            "requestBodyContent": NSNull(),
            "responseBodyContent": "{\"ok\":true}",
            "trafficCategory": "Unknown",
            "processName": "Claude Code",
            "processId": 4321
        ]
        let jsonData = try JSONSerialization.data(withJSONObject: payload)
        let jsonLine = String(decoding: jsonData, as: UTF8.self)

        await manager.handleStdoutLine(jsonLine, generation: manager.currentGeneration)
        await manager.flush()

        XCTAssertEqual(manager.droppedLineCount, 0, "JSON line should parse cleanly")
        XCTAssertEqual(processor.capturedCount, 1, "LogProcessor should store 1 entry")

        // Allow Combine .receive(on: DispatchQueue.main) to deliver the live row.
        let deadline = Date().addingTimeInterval(2.0)
        while interactor.logs.isEmpty && Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        guard let liveRow = interactor.logs.first else {
            XCTFail("Expected live row in LogListInteractor.logs (totalLogsCount=\(interactor.totalLogsCount))")
            return
        }
        XCTAssertEqual(liveRow.path, "/v1/cli")
        XCTAssertEqual(liveRow.processName, "Claude Code")
        XCTAssertEqual(liveRow.processId, 4321)
        XCTAssertNil(liveRow.responseBodyContent)

        let page = try await fetchUseCase.loadPage(
            offset: 0,
            limit: 10,
            searchText: "",
            host: nil,
            filter: .none,
            sort: .newestFirst
        )
        XCTAssertEqual(page.logs.first?.processName, "Claude Code")
        XCTAssertEqual(page.logs.first?.processId, 4321)
    }
}
