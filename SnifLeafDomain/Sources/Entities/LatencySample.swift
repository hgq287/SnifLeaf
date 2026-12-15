//
//  LatencySample.swift
//  SnifLeafDomain
//
//  One request reduced to the two numbers the Benchmarks summary needs.
//

import Foundation

/// The latency and status code of one captured request.
///
/// Benchmarks uses these for the summary cards (average, P95, error rate) and the
/// latency distribution, which cannot be worked out from per group metrics alone.
public struct LatencySample: Equatable, Sendable {
    /// Seconds, like LogEntry.latency.
    public let latency: Double
    public let statusCode: Int

    public init(latency: Double, statusCode: Int) {
        self.latency = latency
        self.statusCode = statusCode
    }
}
