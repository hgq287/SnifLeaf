//
//  BenchmarkRepository.swift
//  SnifLeafDomain
//
//  Port: benchmark query service.
//

import Foundation

public protocol BenchmarkRepository: AnyObject {
    func fetchCategoryBenchmarks(since startDate: Date?) async throws -> [BenchmarkMetrics]
    func fetchEndpointBenchmarks(since startDate: Date?, filterByUrlContains: String?) async throws -> [BenchmarkMetrics]
    /// The latency and status of every request since the date (all requests when nil).
    func fetchLatencySamples(since startDate: Date?) async throws -> [LatencySample]
}
