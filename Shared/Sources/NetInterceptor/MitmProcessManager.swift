//
//  MitmProcessManager.swift
//  Shared
//
//  Supervises the bundled mitmdump process and streams captured JSON lines to LogProcessor.
//

import Foundation
import Combine
import OSLog
import Darwin
import SnifLeafDomain

public enum ProxyState: Equatable, Sendable {
    case stopped
    case starting
    case running
    case stopping
    case failed(String)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .stopped: return "Stopped"
        case .starting: return "Starting"
        case .running: return "Recording"
        case .stopping: return "Stopping"
        case .failed: return "Failed"
        }
    }
}

public enum ProxyStartError: LocalizedError, Equatable {
    case mitmdumpMissing
    case inspectorScriptMissing
    case portInUse(Int)
    case exitedEarly(Int32, String)
    case readinessTimedOut(Int)

    public var errorDescription: String? {
        switch self {
        case .mitmdumpMissing:
            return "Bundled mitmdump binary is missing from the app bundle."
        case .inspectorScriptMissing:
            return "Bundled snifleaf_inspector.py script is missing from the app bundle."
        case .portInUse(let port):
            return "Port \(port) is already in use. Close the other process or pick another port."
        case .exitedEarly(let code, let details):
            if details.isEmpty {
                return "mitmdump exited before it became ready (exit code \(code))."
            }
            return "mitmdump exited early (code \(code)): \(details)"
        case .readinessTimedOut(let port):
            return "mitmdump started, but nothing is listening on port \(port)."
        }
    }
}

/// Checks whether a local TCP port is accepting connections.
public enum TCPPortProbe {
    public static func isAcceptingConnections(host: String = "127.0.0.1", port: Int, timeoutMilliseconds: Int32 = 150) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return false }

        let connectResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if connectResult == 0 {
            return true
        }
        guard errno == EINPROGRESS else { return false }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let pollResult = Darwin.poll(&pfd, 1, timeoutMilliseconds)
        guard pollResult > 0 else { return false }

        var socketError: Int32 = 0
        var errorLength = socklen_t(MemoryLayout<Int32>.size)
        if getsockopt(fd, SOL_SOCKET, SO_ERROR, &socketError, &errorLength) == 0 {
            return socketError == 0
        }
        return false
    }
}

/// Result of parsing one stdout line from mitmdump.
public enum MitmStdoutLine: Equatable {
    case entry(LogEntry)
    case malformedJSON(String)
    case message(String)

    public static func parse(_ line: String) -> MitmStdoutLine {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .message("") }
        if trimmed.hasPrefix("{") {
            if let data = trimmed.data(using: .utf8) {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .secondsSince1970
                if let entry = try? decoder.decode(LogEntry.self, from: data) {
                    return .entry(entry)
                }
            }
            return .malformedJSON(trimmed)
        }
        return .message(trimmed)
    }
}

/// Streams complete UTF-8 lines from a Pipe without blocking Swift Concurrency threads
/// or waiting for a large internal buffer to fill.
public enum PipeLineReader {
    public static func lines(from fileHandle: FileHandle) -> AsyncStream<String> {
        AsyncStream { continuation in
            let lock = NSLock()
            var buffer = Data()
            var finished = false

            func drainLines(flushRemaining: Bool) -> [String] {
                var results: [String] = []
                while let newlineIndex = buffer.firstIndex(of: 0x0A) {
                    var lineData = buffer[buffer.startIndex..<newlineIndex]
                    if lineData.last == 0x0D {
                        lineData = lineData.dropLast()
                    }
                    results.append(String(decoding: lineData, as: UTF8.self))
                    buffer.removeSubrange(buffer.startIndex...newlineIndex)
                }
                if flushRemaining && !buffer.isEmpty {
                    var lineData = buffer[...]
                    if lineData.last == 0x0D {
                        lineData = lineData.dropLast()
                    }
                    results.append(String(decoding: lineData, as: UTF8.self))
                    buffer.removeAll(keepingCapacity: false)
                }
                return results
            }

            fileHandle.readabilityHandler = { handle in
                let chunk = handle.availableData
                lock.lock()
                if finished {
                    lock.unlock()
                    return
                }
                if chunk.isEmpty {
                    finished = true
                    handle.readabilityHandler = nil
                    let tail = drainLines(flushRemaining: true)
                    lock.unlock()
                    for line in tail {
                        continuation.yield(line)
                    }
                    continuation.finish()
                    return
                }
                buffer.append(chunk)
                let ready = drainLines(flushRemaining: false)
                lock.unlock()
                for line in ready {
                    continuation.yield(line)
                }
            }

            continuation.onTermination = { _ in
                lock.lock()
                finished = true
                fileHandle.readabilityHandler = nil
                buffer.removeAll(keepingCapacity: false)
                lock.unlock()
            }
        }
    }
}

@MainActor
public final class MitmProcessManager: ObservableObject {
    private let logger = Logger(subsystem: "com.snifleaf.Shared", category: "ProxyEngine")

    @Published public private(set) var state: ProxyState = .stopped
    @Published public private(set) var isProxyRunning: Bool = false
    @Published public private(set) var latestMitmLog: String = "Idle"
    @Published public private(set) var lastError: String?
    @Published public private(set) var processIdentifier: Int32?
    @Published public private(set) var startedAt: Date?
    @Published public private(set) var droppedLineCount: Int = 0
    @Published public private(set) var bufferedCount: Int = 0
    @Published public private(set) var recentStderrLines: [String] = []
    @Published public var captureMode: CaptureModeKind = .regular
    @Published public var localInterceptSpec: String = ""

    public let listenHost: String
    public let listenPort: Int
    public let confdirURL: URL?
    public let logProcessor: LogProcessor

    private var process: Process?
    private var generation: UInt64 = 0
    private var logEntryBuffer: [LogEntry] = []
    private var flushTask: Task<Void, Never>?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var stdoutTask: Task<Void, Never>?
    private var stderrTask: Task<Void, Never>?

    private let flushIntervalNanoseconds: UInt64 = 1_000_000_000
    private let maxBufferCount = 100
    private let maxStderrLines = 50
    private let readinessTimeoutSeconds: TimeInterval = 8.0
    private let stopGracePeriodSeconds: TimeInterval = 1.5
    private let portProbe: (String, Int) -> Bool

    public init(
        logProcessor: LogProcessor,
        listenHost: String = "127.0.0.1",
        listenPort: Int = 8080,
        confdirURL: URL? = nil,
        portProbe: @escaping (String, Int) -> Bool = { host, port in
            TCPPortProbe.isAcceptingConnections(host: host, port: port)
        }
    ) {
        self.logProcessor = logProcessor
        self.listenHost = listenHost
        self.listenPort = listenPort
        self.confdirURL = confdirURL
        self.portProbe = portProbe
    }

    public var listenAddressDisplay: String {
        "\(listenHost):\(listenPort)"
    }

    /// Path to SnifLeaf's mitmproxy CA certificate file.
    public var caCertificateURL: URL? {
        confdirURL?.appendingPathComponent("mitmproxy-ca-cert.pem")
    }

    /// Control file watched by snifleaf_inspector.py for live set_intercept updates.
    public var liveInterceptFileURL: URL? {
        confdirURL?.appendingPathComponent("snifleaf-local-intercept.txt")
    }

    /// Builds the mitmdump CLI arguments for the chosen capture mode and local spec.
    public func buildArguments(
        scriptPath: String,
        mode: CaptureModeKind,
        localSpec: String
    ) -> [String] {
        var arguments = [
            "-s", scriptPath,
            "--mode", "regular",
        ]
        if mode == .localApps {
            arguments.append(contentsOf: [
                "--mode", LocalCaptureSpecBuilder.modeArgument(forSpec: localSpec),
            ])
        }
        arguments.append(contentsOf: [
            "--listen-host", listenHost,
            "--listen-port", String(listenPort),
            "--set", "block_global=false",
        ])
        if let confdirURL {
            arguments.append(contentsOf: ["--set", "confdir=\(confdirURL.path)"])
        }
        return arguments
    }

    /// Updates the active local capture spec. When already running in localApps mode,
    /// writes to the control file so snifleaf_inspector.py calls set_intercept live.
    public func updateLocalInterceptSpec(_ spec: String) {
        let normalized = LocalCaptureSpecBuilder.normalizedSpec(from: spec.split(separator: ",").map(String.init))
        localInterceptSpec = normalized
        guard captureMode == .localApps, isProxyRunning, let fileURL = liveInterceptFileURL else {
            return
        }
        try? normalized.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    /// Starts capture with an explicit mode and optional local spec.
    public func startProxy(mode: CaptureModeKind, localSpec: String = "") async throws {
        captureMode = mode
        localInterceptSpec = LocalCaptureSpecBuilder.normalizedSpec(from: localSpec.split(separator: ",").map(String.init))
        try await startProxy()
    }

    public var currentGeneration: UInt64 {
        generation
    }

    // MARK: - Lifecycle

    public func startProxy() async throws {
        await stopProxyAndWait()

        generation &+= 1
        let launchGeneration = generation
        setState(.starting)
        lastError = nil

        let mitmdumpPath: String
        let scriptPath: String
        do {
            mitmdumpPath = try resolveMitmdumpPath()
            scriptPath = try resolveInspectorScriptPath()
        } catch {
            failStart(error, for: launchGeneration)
            throw error
        }

        if portProbe(listenHost, listenPort) {
            let error = ProxyStartError.portInUse(listenPort)
            failStart(error, for: launchGeneration)
            throw error
        }

        if let confdirURL {
            try? FileManager.default.createDirectory(at: confdirURL, withIntermediateDirectories: true)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: confdirURL.path)
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        let newTask = Process()
        newTask.executableURL = URL(fileURLWithPath: mitmdumpPath)

        let arguments = buildArguments(
            scriptPath: scriptPath,
            mode: captureMode,
            localSpec: localInterceptSpec
        )
        newTask.arguments = arguments

        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        if captureMode == .localApps, let interceptFile = liveInterceptFileURL {
            try? localInterceptSpec.write(to: interceptFile, atomically: true, encoding: .utf8)
            env["SNIFLEAF_INTERCEPT_FILE"] = interceptFile.path
        }
        newTask.environment = env
        newTask.standardInput = FileHandle.nullDevice
        newTask.standardOutput = stdoutPipe
        newTask.standardError = stderrPipe

        self.stdoutPipe = stdoutPipe
        self.stderrPipe = stderrPipe
        recentStderrLines.removeAll()
        listenToStdout(stdoutPipe, generation: launchGeneration)
        listenToStderr(stderrPipe, generation: launchGeneration)

        newTask.terminationHandler = { [weak self] terminated in
            Task { @MainActor in
                self?.handleProcessExit(terminated, generation: launchGeneration)
            }
        }

        do {
            try newTask.run()
            // Close the parent's copies of the write ends so EOF arrives as soon as mitmdump exits.
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForWriting.close()
        } catch {
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForWriting.close()
            tearDownPipes()
            failStart(error, for: launchGeneration)
            throw error
        }

        self.process = newTask
        self.processIdentifier = newTask.processIdentifier

        let ready = await waitForReadiness(process: newTask, generation: launchGeneration)
        guard generation == launchGeneration else { return }

        if !ready {
            let error: ProxyStartError
            if !newTask.isRunning {
                let tail = recentStderrLines.suffix(3).joined(separator: " | ")
                error = .exitedEarly(newTask.terminationStatus, tail)
            } else {
                await terminateProcessStaged(newTask)
                error = .readinessTimedOut(listenPort)
            }
            self.process = nil
            self.processIdentifier = nil
            failStart(error, for: launchGeneration)
            throw error
        }

        self.startedAt = Date()
        setState(.running)
        startFlushTimer(generation: launchGeneration)
        logger.info("Proxy engine listening on \(self.listenAddressDisplay, privacy: .public) (pid \(newTask.processIdentifier)).")
    }

    public func stopProxy() {
        Task { @MainActor in
            await stopProxyAndWait()
        }
    }

    public func stopProxyAndWait() async {
        generation &+= 1
        flushTask?.cancel()
        flushTask = nil
        tearDownPipes()

        let runningProcess = process
        process = nil

        if runningProcess != nil {
            setState(.stopping)
        }

        await flush()

        if let runningProcess {
            await terminateProcessStaged(runningProcess)
        }

        processIdentifier = nil
        startedAt = nil
        if case .failed = state {
            // Preserve failure message if already failed.
        } else {
            setState(.stopped)
        }
    }

    /// Synchronous, bounded cleanup called from NSApplication.willTerminateNotification.
    public func terminateSynchronously() {
        generation &+= 1
        flushTask?.cancel()
        flushTask = nil
        tearDownPipes()

        guard let runningProcess = process else { return }
        process = nil
        if runningProcess.isRunning {
            runningProcess.terminate()
            let deadline = Date().addingTimeInterval(1.0)
            while runningProcess.isRunning && Date() < deadline {
                usleep(25_000)
            }
            if runningProcess.isRunning {
                kill(runningProcess.processIdentifier, SIGKILL)
            }
        }
        processIdentifier = nil
        startedAt = nil
        setState(.stopped)
    }

    // MARK: - Supervision Helpers

    private func waitForReadiness(process: Process, generation launchGeneration: UInt64) async -> Bool {
        let deadline = Date().addingTimeInterval(readinessTimeoutSeconds)
        while Date() < deadline {
            if generation != launchGeneration { return false }
            if !process.isRunning { return false }
            if portProbe(listenHost, listenPort) {
                return true
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return process.isRunning && portProbe(listenHost, listenPort)
    }

    private func terminateProcessStaged(_ runningProcess: Process) async {
        guard runningProcess.isRunning else { return }
        runningProcess.terminate()
        let deadline = Date().addingTimeInterval(stopGracePeriodSeconds)
        while runningProcess.isRunning && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        if runningProcess.isRunning {
            kill(runningProcess.processIdentifier, SIGKILL)
            let killDeadline = Date().addingTimeInterval(0.5)
            while runningProcess.isRunning && Date() < killDeadline {
                try? await Task.sleep(nanoseconds: 25_000_000)
            }
        }
    }

    private func handleProcessExit(_ terminated: Process, generation launchGeneration: UInt64) {
        // Ignore stale termination callbacks from an older process launch.
        guard generation == launchGeneration else { return }
        flushTask?.cancel()
        flushTask = nil
        process = nil
        processIdentifier = nil
        startedAt = nil

        Task { @MainActor in
            await self.flush()
        }

        let code = terminated.terminationStatus
        if code == 0 || terminated.terminationReason == .exit && state == .stopping {
            setState(.stopped)
        } else {
            let tail = recentStderrLines.suffix(2).joined(separator: " | ")
            let message = tail.isEmpty
                ? "mitmdump stopped unexpectedly (exit code \(code))."
                : "mitmdump stopped (code \(code)): \(tail)"
            lastError = message
            latestMitmLog = "[stderr] \(message)"
            setState(.failed(message))
        }
    }

    private func failStart(_ error: Error, for launchGeneration: UInt64) {
        guard generation == launchGeneration else { return }
        let message = error.localizedDescription
        lastError = message
        latestMitmLog = "[stderr] \(message)"
        setState(.failed(message))
    }

    private func setState(_ newState: ProxyState) {
        state = newState
        isProxyRunning = newState.isRunning
    }

    // MARK: - Ingestion Pipeline

    private func tearDownPipes() {
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        stdoutTask?.cancel()
        stdoutTask = nil
        stderrTask?.cancel()
        stderrTask = nil
        stdoutPipe = nil
        stderrPipe = nil
    }

    private func listenToStdout(_ pipe: Pipe, generation launchGeneration: UInt64) {
        let stream = PipeLineReader.lines(from: pipe.fileHandleForReading)
        stdoutTask = Task { [weak self] in
            for await line in stream {
                if Task.isCancelled { break }
                await self?.handleStdoutLine(line, generation: launchGeneration)
            }
        }
    }

    private func listenToStderr(_ pipe: Pipe, generation launchGeneration: UInt64) {
        let stream = PipeLineReader.lines(from: pipe.fileHandleForReading)
        stderrTask = Task { [weak self] in
            for await line in stream {
                if Task.isCancelled { break }
                await self?.handleStderrLine(line, generation: launchGeneration)
            }
        }
    }

    public func handleStdoutLine(_ line: String, generation launchGeneration: UInt64) async {
        guard generation == launchGeneration else { return }
        switch MitmStdoutLine.parse(line) {
        case .entry(let entry):
            latestMitmLog = "\(entry.method) \(entry.url)"
            logEntryBuffer.append(entry)
            bufferedCount = logEntryBuffer.count
            if logEntryBuffer.count >= maxBufferCount {
                await flush()
            }
        case .malformedJSON(let raw):
            droppedLineCount += 1
            let preview = String(raw.prefix(100))
            latestMitmLog = "[stderr] Dropped invalid JSON line: \(preview)"
        case .message(let text):
            guard !text.isEmpty else { return }
            latestMitmLog = String(text.prefix(160))
        }
    }

    public func handleStderrLine(_ line: String, generation launchGeneration: UInt64) async {
        guard generation == launchGeneration else { return }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentStderrLines.append(trimmed)
        if recentStderrLines.count > maxStderrLines {
            recentStderrLines.removeFirst(recentStderrLines.count - maxStderrLines)
        }
        latestMitmLog = "[stderr] \(String(trimmed.prefix(160)))"
    }

    private func startFlushTimer(generation launchGeneration: UInt64) {
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: self?.flushIntervalNanoseconds ?? 1_000_000_000)
                if Task.isCancelled { break }
                guard let self, self.generation == launchGeneration else { break }
                await self.flush()
            }
        }
    }

    public func flush() async {
        guard !logEntryBuffer.isEmpty else { return }
        let batch = logEntryBuffer
        logEntryBuffer.removeAll()
        bufferedCount = 0
        await logProcessor.processBatchNewLogs(batch)
    }

    private func resolveMitmdumpPath() throws -> String {
        if let bundlePath = Bundle.main.path(forResource: "mitmproxy.app", ofType: nil) {
            let binary = bundlePath + "/Contents/MacOS/mitmdump"
            if FileManager.default.isExecutableFile(atPath: binary) {
                return binary
            }
        }
        throw ProxyStartError.mitmdumpMissing
    }

    private func resolveInspectorScriptPath() throws -> String {
        if let scriptURL = Bundle.main.url(forResource: "snifleaf_inspector", withExtension: "py") {
            return scriptURL.path
        }
        throw ProxyStartError.inspectorScriptMissing
    }
}
