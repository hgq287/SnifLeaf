//
//  SharedTests.swift
//  SharedTests
//

import XCTest
import SnifLeafDomain
@testable import Shared

private final class StubStoreUseCase: CategorizeAndStoreLogUseCase {
    var storedBatches: [[LogEntry]] = []
    var shouldFail = false

    func execute(_ log: LogEntry) async throws {
        try await executeBatch([log])
    }

    func executeBatch(_ logs: [LogEntry]) async throws {
        if shouldFail {
            throw NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Disk full"])
        }
        storedBatches.append(logs)
    }
}

final class SharedTests: XCTestCase {

    func testMitmStdoutLineParsesValidJSON() {
        let json = """
        {"id":null,"timestamp":1798090875,"method":"GET","url":"https://example.com/api","host":"example.com","path":"/api","queryParams":null,"requestSize":0,"responseSize":42,"statusCode":200,"latency":0.12,"requestHeaders":"{}","responseHeaders":"{}","requestBodyContent":null,"responseBodyContent":null,"trafficCategory":"Unknown"}
        """
        if case .entry(let entry) = MitmStdoutLine.parse(json) {
            XCTAssertEqual(entry.method, "GET")
            XCTAssertEqual(entry.url, "https://example.com/api")
            XCTAssertEqual(entry.statusCode, 200)
        } else {
            XCTFail("Expected parsed LogEntry")
        }
    }

    func testMitmStdoutLineFlagsMalformedJSON() {
        if case .malformedJSON = MitmStdoutLine.parse("{not valid json") {
            // Expected
        } else {
            XCTFail("Expected malformedJSON")
        }
    }

    func testMitmStdoutLinePassesThroughPlainMessages() {
        if case .message(let text) = MitmStdoutLine.parse("  Proxy server listening  ") {
            XCTAssertEqual(text, "Proxy server listening")
        } else {
            XCTFail("Expected plain message")
        }
    }

    @MainActor
    func testLogProcessorSerialBatchAndFailureCounters() async {
        let stub = StubStoreUseCase()
        let processor = LogProcessor(categorizeAndStore: stub)
        let entry = LogEntry(
            timestamp: Date(), method: "GET", url: "https://example.com", host: "example.com",
            path: "/", queryParams: nil, requestSize: 0, responseSize: 10, statusCode: 200,
            latency: 0.05, requestHeaders: nil, responseHeaders: nil,
            requestBodyContent: nil, responseBodyContent: nil, trafficCategory: .unknown
        )

        await processor.processBatchNewLogs([entry, entry])
        XCTAssertEqual(processor.capturedCount, 2)
        XCTAssertEqual(processor.failedInsertCount, 0)
        XCTAssertEqual(stub.storedBatches.count, 1)

        stub.shouldFail = true
        await processor.processBatchNewLogs([entry])
        XCTAssertEqual(processor.capturedCount, 2)
        XCTAssertEqual(processor.failedInsertCount, 1)
        XCTAssertEqual(processor.lastInsertError, "Disk full")
    }

    @MainActor
    func testMitmProcessManagerDropsStaleGenerationAndCountsBadJSON() async {
        let stub = StubStoreUseCase()
        let processor = LogProcessor(categorizeAndStore: stub)
        let manager = MitmProcessManager(logProcessor: processor, listenPort: 18099, portProbe: { _, _ in false })
        let gen = manager.currentGeneration

        // Stale generation line is ignored.
        await manager.handleStdoutLine("{broken", generation: gen &+ 1)
        XCTAssertEqual(manager.droppedLineCount, 0)

        // Current generation malformed JSON increments droppedLineCount.
        await manager.handleStdoutLine("{broken", generation: gen)
        XCTAssertEqual(manager.droppedLineCount, 1)

        // Valid JSON buffers and flushes into LogProcessor.
        let validJSON = """
        {"id":null,"timestamp":1798090875,"method":"POST","url":"https://example.com/ok","host":"example.com","path":"/ok","queryParams":null,"requestSize":2,"responseSize":2,"statusCode":201,"latency":0.05,"requestHeaders":null,"responseHeaders":null,"requestBodyContent":null,"responseBodyContent":null,"trafficCategory":"Unknown"}
        """
        await manager.handleStdoutLine(validJSON, generation: gen)
        XCTAssertEqual(manager.bufferedCount, 1)
        await manager.flush()
        XCTAssertEqual(manager.bufferedCount, 0)
        XCTAssertEqual(processor.capturedCount, 1)

        // Stderr lines are recorded separately.
        await manager.handleStderrLine("bind failed", generation: gen)
        XCTAssertEqual(manager.recentStderrLines, ["bind failed"])
    }
}
