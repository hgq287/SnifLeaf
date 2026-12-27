//
//  RustCoreError.swift
//  SnifLeafRustCore
//

import Foundation

public enum RustCoreError: LocalizedError, Equatable, Sendable {
    case nullHandle(String)
    case ffiError(String)
    case invalidUTF8
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .nullHandle(let reason):
            return reason
        case .ffiError(let message):
            return message
        case .invalidUTF8:
            return "Rust core returned invalid UTF-8 data."
        case .decodingFailed(let detail):
            return "Failed to decode Rust core response: \(detail)"
        }
    }
}
