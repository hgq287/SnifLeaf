//
//  BenchmarkServiceTests.swift
//  SnifLeafCoreTests
//
//  The latency samples Benchmarks reads for its summary cards, on a test database.
//

import XCTest
import GRDB
@testable import SnifLeafCore

final class BenchmarkServiceTests: XCTestCase {

    private var service: BenchmarkService!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let manager = GRDBManager.shared
        manager.openDatabase(databaseURL: dir.appendingPathComponent("benchmarks.sqlite3"))
        manager.migrateDatabase()
        service = BenchmarkService(dbPool: manager.dbPool)
    }

    private func insert(latency: Double, status: Int, at date: Date, category: TrafficCategory = .others) async {
        let entry = LogEntry(
            id: nil, timestamp: date, method: "GET", url: "https://example.test/\(status)", host: "example.test",
            path: "/\(status)", queryParams: nil, requestSize: 0, responseSize: 0, statusCode: status, latency: latency,
            requestHeaders: nil, responseHeaders: nil, requestBodyContent: nil, responseBodyContent: nil,
            trafficCategory: category
        )
        await GRDBManager.shared.insertLogEntry(log: entry)
    }

    func testSamplesAreEmptyForAnEmptyDatabase() async throws {
        let samples = try await service.fetchLatencySamples(since: nil)
        XCTAssertTrue(samples.isEmpty)
    }

    func testSamplesRespectTheStartDateAndKeepOrder() async throws {
        let now = Date()
        await insert(latency: 0.3, status: 500, at: now.addingTimeInterval(-7200))
        await insert(latency: 0.1, status: 200, at: now.addingTimeInterval(-60))
        await insert(latency: 0.2, status: 404, at: now.addingTimeInterval(-30))

        let all = try await service.fetchLatencySamples(since: nil)
        XCTAssertEqual(all.map(\.statusCode), [500, 200, 404], "oldest first")

        let lastHour = try await service.fetchLatencySamples(since: now.addingTimeInterval(-3600))
        XCTAssertEqual(lastHour.map(\.statusCode), [200, 404])
        XCTAssertEqual(lastHour.first?.latency ?? 0, 0.1, accuracy: 0.0001)
    }

    func testCategoryBenchmarksForAllTime() async throws {
        // All Time passes no start date. This used to stop the app.
        let now = Date()
        await insert(latency: 0.1, status: 200, at: now.addingTimeInterval(-86_400 * 30))
        await insert(latency: 0.3, status: 500, at: now)
        let metrics = try await service.fetchCategoryBenchmarks(since: nil)
        XCTAssertEqual(metrics.count, 1)
        XCTAssertEqual(metrics.first?.requestCount, 2)
        XCTAssertEqual(metrics.first?.errorRate ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(metrics.first?.p95Latency ?? 0, 0.3, accuracy: 0.0001)
    }

    func testEndpointBenchmarksWithoutAFilterIncludeEveryURL() async throws {
        let now = Date()
        await insert(latency: 0.1, status: 200, at: now)
        await insert(latency: 0.2, status: 404, at: now)
        let metrics = try await service.fetchEndpointBenchmarks(since: nil, filterByUrlContains: nil)
        XCTAssertEqual(Set(metrics.map(\.dimension)), ["https://example.test/200", "https://example.test/404"])
    }
}
