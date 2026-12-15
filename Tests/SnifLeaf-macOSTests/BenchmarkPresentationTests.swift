//
//  BenchmarkPresentationTests.swift
//  SnifLeaf-macOSTests
//
//  The Benchmarks numbers: rows, summary cards, the latency distribution and text.
//

import XCTest

final class BenchmarkRowTests: XCTestCase {

    func testCategoryRowConvertsSecondsToMilliseconds() {
        let row = BenchmarkRow.category("Email", requestCount: 3, averageSeconds: 0.218, p95Seconds: 0.5, errorRate: 0.25)
        XCTAssertEqual(row.averageMs, 218, accuracy: 0.0001)
        XCTAssertEqual(row.p95Ms, 500, accuracy: 0.0001)
        XCTAssertNil(row.host)
        XCTAssertEqual(row.level, .normal)
    }

    func testUnknownCategoryNamesAreShownAsStored() {
        // Older versions saved names like "API" that are not in TrafficCategory any more.
        XCTAssertEqual(BenchmarkRow.category("API", requestCount: 1, averageSeconds: 0, p95Seconds: 0, errorRate: 0).name, "API")
        XCTAssertEqual(BenchmarkRow.category("  ", requestCount: 1, averageSeconds: 0, p95Seconds: 0, errorRate: 0).name, "Unknown")
    }

    func testEndpointPartsDropSchemeWwwAndQuery() {
        let parts = BenchmarkRow.endpointParts("https://www.example.com/a/b?x=1")
        XCTAssertEqual(parts.path, "/a/b")
        XCTAssertEqual(parts.host, "example.com")
        XCTAssertEqual(BenchmarkRow.endpointParts("http://example.test").path, "/")
    }

    func testEndpointTextThatIsNotAURLIsKeptWhole() {
        let parts = BenchmarkRow.endpointParts("/relative/path")
        XCTAssertEqual(parts.path, "/relative/path")
        XCTAssertNil(parts.host)
    }

    func testSortedBySlowestWithStableTies() {
        let rows = [
            BenchmarkRow.category("b", requestCount: 1, averageSeconds: 0.1, p95Seconds: 0.1, errorRate: 0),
            BenchmarkRow.category("a", requestCount: 1, averageSeconds: 0.1, p95Seconds: 0.1, errorRate: 0),
            BenchmarkRow.category("slow", requestCount: 1, averageSeconds: 2, p95Seconds: 3, errorRate: 0),
        ]
        XCTAssertEqual(BenchmarkRow.sortedBySlowest(rows).map(\.name), ["slow", "a", "b"])
    }

    func testChartScaleLeavesRoomAndIsNeverZero() {
        let rows = [BenchmarkRow.category("x", requestCount: 1, averageSeconds: 0.5, p95Seconds: 1, errorRate: 0)]
        XCTAssertEqual(BenchmarkRow.chartScale(for: rows), 1040, accuracy: 0.001)
        XCTAssertEqual(BenchmarkRow.chartScale(for: []), 1)
        let zero = [BenchmarkRow.category("x", requestCount: 1, averageSeconds: 0, p95Seconds: 0, errorRate: 0)]
        XCTAssertEqual(BenchmarkRow.chartScale(for: zero), 1)
    }

    func testLatencyLevels() {
        XCTAssertEqual(BenchmarkLatencyLevel(milliseconds: 399.9), .normal)
        XCTAssertEqual(BenchmarkLatencyLevel(milliseconds: 400), .slow)
        XCTAssertEqual(BenchmarkLatencyLevel(milliseconds: 999), .slow)
        XCTAssertEqual(BenchmarkLatencyLevel(milliseconds: 1000), .verySlow)
    }
}

final class BenchmarkSummaryTests: XCTestCase {

    func testEmptyInputGivesEmptySummary() {
        XCTAssertEqual(BenchmarkSummary.make(latencies: [], statusCodes: []), .empty)
    }

    func testAverageP95AndErrorRate() {
        let latencies = (1...20).map { Double($0) / 100 }  // 10 ms to 200 ms
        let codes = Array(repeating: 200, count: 17) + [404, 500, 503]
        let summary = BenchmarkSummary.make(latencies: latencies, statusCodes: codes)
        XCTAssertEqual(summary.requestCount, 20)
        XCTAssertEqual(summary.averageMs, 105, accuracy: 0.0001)
        XCTAssertEqual(summary.p95Ms, 190, accuracy: 0.0001, "nearest rank: the 19th of 20")
        XCTAssertEqual(summary.errorRate, 0.15, accuracy: 0.0001)
        XCTAssertTrue(summary.isErrorRateHigh)
    }

    func testOneRequest() {
        let summary = BenchmarkSummary.make(latencies: [0.25], statusCodes: [200])
        XCTAssertEqual(summary.p95Ms, 250, accuracy: 0.0001)
        XCTAssertEqual(summary.errorRate, 0)
        XCTAssertFalse(summary.isErrorRateHigh)
    }

    func testErrorRateAtTenPercentIsNotHigh() {
        let summary = BenchmarkSummary.make(latencies: Array(repeating: 0.1, count: 10), statusCodes: [400] + Array(repeating: 200, count: 9))
        XCTAssertFalse(summary.isErrorRateHigh)
    }
}

final class LatencyHistogramTests: XCTestCase {

    func testBucketsAndLabels() {
        let buckets = LatencyHistogram.buckets(latencies: [0.01, 0.05, 0.099, 0.15, 0.3, 0.5, 1.5, 2.0, 9])
        XCTAssertEqual(buckets.map(\.count), [1, 2, 1, 1, 1, 1, 2])
        XCTAssertEqual(buckets.map(\.label), ["50", "100", "200", "400", "1 s", "2 s", "2 s+"])
        XCTAssertEqual(buckets.map(\.level), [.normal, .normal, .normal, .normal, .slow, .verySlow, .verySlow])
    }

    func testEmptyInputGivesSevenEmptyBuckets() {
        let buckets = LatencyHistogram.buckets(latencies: [])
        XCTAssertEqual(buckets.count, 7)
        XCTAssertTrue(buckets.allSatisfy { $0.count == 0 })
    }
}

final class BenchmarkFormatTests: XCTestCase {

    func testShortAndSplitValues() {
        XCTAssertEqual(BenchmarkFormat.short(965.4), "965 ms")
        XCTAssertEqual(BenchmarkFormat.short(1890), "1.89 s")
        XCTAssertEqual(BenchmarkFormat.valueAndUnit(413.2).value, "413")
        XCTAssertEqual(BenchmarkFormat.valueAndUnit(2310).unit, "s")
    }

    func testTableNumbers() {
        XCTAssertEqual(BenchmarkFormat.milliseconds(1887.555), "1887.56")
        XCTAssertEqual(BenchmarkFormat.percent(0.3333, decimals: 2), "33.33")
        XCTAssertEqual(BenchmarkFormat.percent(0.234, decimals: 1), "23.4")
        XCTAssertEqual(BenchmarkFormat.secondsLabel(1500), "1.5 s")
    }
}
