//
//  RustTrafficEngine.swift
//  SnifLeafRustCore
//
//  Thread-safe Swift wrapper around snifleaf-core's category and secret engine.
//

@_implementationOnly import CSnifLeafCore
import Foundation
import SnifLeafDomain

public struct RustSecretScanResult: Equatable, Sendable {
    public let redactedText: String
    public let findings: [SecretFinding]

    public init(redactedText: String, findings: [SecretFinding]) {
        self.redactedText = redactedText
        self.findings = findings
    }
}

public final class RustTrafficEngine: @unchecked Sendable {
    private let handle: OpaquePointer
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public static var coreVersion: String {
        guard let ptr = snifleaf_core_version() else { return "unknown" }
        defer { snifleaf_string_free(ptr) }
        guard let data = String(cString: ptr).data(using: .utf8),
              let env = try? JSONDecoder().decode(RustEnvelope<String>.self, from: data),
              env.ok, let version = env.data else {
            return "unknown"
        }
        return version
    }

    /// Creates a Rust engine. Passing nil for either rules JSON loads built-in default rules.
    public init(
        categoryRulesJSON: String? = nil,
        secretRulesJSON: String? = nil,
        maxBodyScanBytes: Int = 512 * 1024
    ) throws {
        let ptr: OpaquePointer? = withOptionalCString(categoryRulesJSON) { catPtr in
            withOptionalCString(secretRulesJSON) { secPtr in
                snifleaf_engine_new(catPtr, secPtr, max(0, maxBodyScanBytes))
            }
        }
        guard let ptr else {
            throw RustCoreError.nullHandle("Failed to initialize RustTrafficEngine from provided rules JSON.")
        }
        self.handle = ptr
    }

    deinit {
        snifleaf_engine_free(handle)
    }

    public func categorize(_ entry: LogEntry) throws -> TrafficCategory {
        let dto = RustLogEntryDTO(from: entry)
        let json = try encodeJSON(dto)
        let raw: String = try callJSONFFI {
            json.withCString { snifleaf_engine_categorize_json(handle, $0) }
        }
        return TrafficCategory.fromString(raw)
    }

    public func scan(text: String, location: SecretLocation) throws -> RustSecretScanResult {
        let req = RustScanTextRequestDTO(text: text, location: location.rawValue)
        let json = try encodeJSON(req)
        let response: RustScanTextResponseDTO = try callJSONFFI {
            json.withCString { snifleaf_engine_scan_text_json(handle, $0) }
        }
        return RustSecretScanResult(redactedText: response.redactedText, findings: response.findings)
    }

    public func redactLog(
        _ entry: LogEntry,
        redactSecrets: Bool = true,
        redactHeaders: Bool = false
    ) throws -> LogEntry {
        let dto = RustLogEntryDTO(from: entry)
        let json = try encodeJSON(dto)
        let updated: RustLogEntryDTO = try callJSONFFI {
            json.withCString { snifleaf_engine_redact_log_json(handle, $0, redactSecrets, redactHeaders) }
        }
        return updated.toDomain()
    }

    public func prepareLog(
        _ entry: LogEntry,
        redactSecrets: Bool = true,
        redactHeaders: Bool = true
    ) throws -> LogEntry {
        let dto = RustLogEntryDTO(from: entry)
        let json = try encodeJSON(dto)
        let prepared: RustLogEntryDTO = try callJSONFFI {
            json.withCString { snifleaf_engine_prepare_log_json(handle, $0, redactSecrets, redactHeaders) }
        }
        return prepared.toDomain()
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        guard let str = String(data: data, encoding: .utf8) else {
            throw RustCoreError.invalidUTF8
        }
        return str
    }

    private func callJSONFFI<T: Decodable>(_ call: () -> UnsafeMutablePointer<CChar>?) throws -> T {
        guard let rawPtr = call() else {
            throw RustCoreError.ffiError("Rust FFI returned a null response pointer.")
        }
        defer { snifleaf_string_free(rawPtr) }
        let rawString = String(cString: rawPtr)
        guard let data = rawString.data(using: .utf8) else {
            throw RustCoreError.invalidUTF8
        }
        let envelope: RustEnvelope<T>
        do {
            envelope = try decoder.decode(RustEnvelope<T>.self, from: data)
        } catch {
            throw RustCoreError.decodingFailed(error.localizedDescription)
        }
        guard envelope.ok else {
            throw RustCoreError.ffiError(envelope.error ?? "Unknown Rust engine error.")
        }
        guard let payload = envelope.data else {
            throw RustCoreError.decodingFailed("Missing data payload in Rust response.")
        }
        return payload
    }
}

func withOptionalCString<R>(_ string: String?, _ body: (UnsafePointer<CChar>?) -> R) -> R {
    if let string {
        return string.withCString { body($0) }
    }
    return body(nil)
}
