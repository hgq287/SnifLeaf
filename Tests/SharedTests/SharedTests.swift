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

    func testMitmStdoutLineParsesProcessAttribution() {
        let json = """
        {"id":null,"timestamp":1798090875,"method":"POST","url":"https://api.anthropic.com/v1/messages","host":"api.anthropic.com","path":"/v1/messages","queryParams":null,"requestSize":24,"responseSize":128,"statusCode":200,"latency":0.35,"requestHeaders":"{}","responseHeaders":"{}","requestBodyContent":null,"responseBodyContent":null,"trafficCategory":"Unknown","processName":"Claude Code","processId":7788}
        """
        if case .entry(let entry) = MitmStdoutLine.parse(json) {
            XCTAssertEqual(entry.processName, "Claude Code")
            XCTAssertEqual(entry.processId, 7788)
        } else {
            XCTFail("Expected parsed LogEntry with process attribution")
        }
    }

    func testCLISessionLauncherClaudeCodePreset() {
        let certURL = URL(fileURLWithPath: "/Users/test/Library/Application Support/SnifLeaf/mitmproxy/mitmproxy-ca-cert.pem")
        let config = CLISessionConfiguration(
            preset: .claudeCode,
            listenHost: "127.0.0.1",
            listenPort: 8080,
            caCertificateURL: certURL
        )
        let env = Dictionary(uniqueKeysWithValues: CLISessionLauncher.environmentVariables(for: config))
        XCTAssertEqual(env["HTTPS_PROXY"], "http://snifleaf:Claude%20Code@127.0.0.1:8080")
        XCTAssertEqual(env["HTTP_PROXY"], "http://snifleaf:Claude%20Code@127.0.0.1:8080")
        XCTAssertEqual(env["NODE_EXTRA_CA_CERTS"], certURL.path)
        XCTAssertNil(env["CODEX_CA_CERTIFICATE"])

        let command = CLISessionLauncher.shellCommand(for: config)
        XCTAssertTrue(command.contains("HTTPS_PROXY='http://snifleaf:Claude%20Code@127.0.0.1:8080'"))
        XCTAssertTrue(command.contains("NODE_EXTRA_CA_CERTS='/Users/test/Library/Application Support/SnifLeaf/mitmproxy/mitmproxy-ca-cert.pem'"))
        XCTAssertTrue(command.hasSuffix(" claude"))
    }

    func testCLISessionLauncherCodexCLIPreset() {
        let certURL = URL(fileURLWithPath: "/tmp/snifleaf-ca/mitmproxy-ca-cert.pem")
        let config = CLISessionConfiguration(
            preset: .codexCLI,
            listenHost: "127.0.0.1",
            listenPort: 18080,
            caCertificateURL: certURL
        )
        let env = Dictionary(uniqueKeysWithValues: CLISessionLauncher.environmentVariables(for: config))
        XCTAssertEqual(env["HTTPS_PROXY"], "http://snifleaf:Codex%20CLI@127.0.0.1:18080")
        XCTAssertEqual(env["CODEX_CA_CERTIFICATE"], certURL.path)
        XCTAssertNil(env["NODE_EXTRA_CA_CERTS"])

        let command = CLISessionLauncher.shellCommand(for: config)
        XCTAssertTrue(command.hasSuffix(" codex"))
    }

    func testCLISessionLauncherCustomCommandAndShellEscaping() {
        let certURL = URL(fileURLWithPath: "/tmp/ca/mitmproxy-ca-cert.pem")
        let config = CLISessionConfiguration(
            preset: .custom,
            listenHost: "127.0.0.1",
            listenPort: 8080,
            caCertificateURL: certURL,
            workingDirectory: "/Users/hg's mac/My App",
            customCommand: "curl https://example.com",
            sourceAppLabel: "My Tool",
            includeAttributionCredentials: false
        )
        let env = Dictionary(uniqueKeysWithValues: CLISessionLauncher.environmentVariables(for: config))
        XCTAssertEqual(env["HTTPS_PROXY"], "http://127.0.0.1:8080")
        XCTAssertEqual(env["SSL_CERT_FILE"], certURL.path)
        XCTAssertEqual(env["REQUESTS_CA_BUNDLE"], certURL.path)
        XCTAssertEqual(env["NODE_EXTRA_CA_CERTS"], certURL.path)
        XCTAssertEqual(env["CODEX_CA_CERTIFICATE"], certURL.path)

        let command = CLISessionLauncher.shellCommand(for: config)
        XCTAssertTrue(command.hasPrefix("cd '/Users/hg'\\''s mac/My App' && "))
        XCTAssertTrue(command.hasSuffix(" curl https://example.com"))
    }

    func testLocalCaptureSpecBuilderExpandsCursorWithAndWithoutChildren() {
        let withoutChildren = LocalCaptureSpecBuilder.expandedExecutables(
            enabledPresetIDs: ["cursor"],
            includeChildrenForPresetIDs: [],
            customTargets: []
        )
        XCTAssertEqual(withoutChildren, ["Cursor"])

        let withChildren = LocalCaptureSpecBuilder.expandedExecutables(
            enabledPresetIDs: ["cursor"],
            includeChildrenForPresetIDs: ["cursor"],
            customTargets: ["curl", "Cursor", "  "]
        )
        XCTAssertTrue(withChildren.contains("Cursor"))
        XCTAssertTrue(withChildren.contains("Cursor Helper"))
        XCTAssertTrue(withChildren.contains("node"))
        XCTAssertTrue(withChildren.contains("curl"))
        XCTAssertEqual(withChildren.filter { $0.lowercased() == "cursor" }.count, 1)

        let modeArg = LocalCaptureSpecBuilder.modeArgument(forSpec: LocalCaptureSpecBuilder.normalizedSpec(from: withoutChildren))
        XCTAssertEqual(modeArg, "local:Cursor")
        XCTAssertEqual(LocalCaptureSpecBuilder.modeArgument(forSpec: "  "), "local")
    }

    @MainActor
    func testMitmProcessManagerBuildsRegularAndLocalArguments() {
        let processor = LogProcessor(categorizeAndStore: StubStoreUseCase())
        let confdir = URL(fileURLWithPath: "/tmp/snifleaf-conf", isDirectory: true)
        let manager = MitmProcessManager(
            logProcessor: processor,
            listenHost: "127.0.0.1",
            listenPort: 18088,
            confdirURL: confdir
        )

        let regularArgs = manager.buildArguments(scriptPath: "/tmp/inspector.py", mode: .regular, localSpec: "")
        XCTAssertTrue(regularArgs.contains("regular"))
        XCTAssertFalse(regularArgs.contains(where: { $0.hasPrefix("local:") }))
        XCTAssertTrue(regularArgs.contains("18088"))

        let localArgs = manager.buildArguments(scriptPath: "/tmp/inspector.py", mode: .localApps, localSpec: "Cursor,node")
        XCTAssertTrue(localArgs.contains("regular"))
        XCTAssertTrue(localArgs.contains("local:Cursor,node"))
        XCTAssertTrue(localArgs.contains("confdir=/tmp/snifleaf-conf"))
    }

    @MainActor
    func testPipeLineReaderStreamsMultipleSequentialRequestsImmediately() async throws {
        let stub = StubStoreUseCase()
        let processor = LogProcessor(categorizeAndStore: stub)
        let manager = MitmProcessManager(logProcessor: processor, listenPort: 18098, portProbe: { _, _ in false })
        let gen = manager.currentGeneration

        let pipe = Pipe()
        let stream = PipeLineReader.lines(from: pipe.fileHandleForReading)

        var receivedLines: [String] = []
        let readerTask = Task {
            for await line in stream {
                receivedLines.append(line)
                await manager.handleStdoutLine(line, generation: gen)
                if receivedLines.count == 3 {
                    break
                }
            }
        }

        let line1 = #"{"id":null,"timestamp":1798090875,"method":"POST","url":"https://api.example.com/v1/one","host":"api.example.com","path":"/v1/one","queryParams":null,"requestSize":2,"responseSize":2,"statusCode":200,"latency":0.05,"requestHeaders":"{}","responseHeaders":"{}","requestBodyContent":null,"responseBodyContent":null,"trafficCategory":"Unknown","processName":"Claude Code","processId":101}"# + "\n"
        let line2PartA = #"{"id":null,"timestamp":1798090876,"method":"GET","url":"https://api.example.com/v1/two","#
        let line2PartB = #""host":"api.example.com","path":"/v1/two","queryParams":null,"requestSize":0,"responseSize":2,"statusCode":200,"latency":0.04,"requestHeaders":"{}","responseHeaders":"{}","requestBodyContent":null,"responseBodyContent":null,"trafficCategory":"Unknown","processName":"Codex CLI","processId":102}"# + "\n"
        let line3 = #"{"id":null,"timestamp":1798090877,"method":"POST","url":"https://api.example.com/v1/three","host":"api.example.com","path":"/v1/three","queryParams":null,"requestSize":4,"responseSize":4,"statusCode":201,"latency":0.06,"requestHeaders":"{}","responseHeaders":"{}","requestBodyContent":null,"responseBodyContent":null,"trafficCategory":"Unknown","processName":"Cursor","processId":103}"# + "\n"

        // Write 3 sequential requests without closing the write end, confirming lines arrive live.
        pipe.fileHandleForWriting.write(Data(line1.utf8))
        try await Task.sleep(nanoseconds: 50_000_000)
        pipe.fileHandleForWriting.write(Data(line2PartA.utf8))
        try await Task.sleep(nanoseconds: 25_000_000)
        pipe.fileHandleForWriting.write(Data(line2PartB.utf8))
        try await Task.sleep(nanoseconds: 50_000_000)
        pipe.fileHandleForWriting.write(Data(line3.utf8))

        await readerTask.value
        try? pipe.fileHandleForWriting.close()

        await manager.flush()
        XCTAssertEqual(receivedLines.count, 3)
        XCTAssertEqual(processor.capturedCount, 3)
        let saved = stub.storedBatches.flatMap { $0 }
        XCTAssertEqual(saved.map(\.path), ["/v1/one", "/v1/two", "/v1/three"])
        XCTAssertEqual(saved.map(\.processName), ["Claude Code", "Codex CLI", "Cursor"])
    }
}
