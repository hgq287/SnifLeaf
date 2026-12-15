//
//  AnomalyPresentationTests.swift
//  SnifLeaf-macOSTests
//
//  Reasons, counts, usual latency and the comparison bars of the anomalies screen.
//

import XCTest

final class AnomalyPresentationTests: XCTestCase {

    func testReasonFromStatusCode() {
        XCTAssertEqual(AnomalyReason(statusCode: 500), .serverError)
        XCTAssertEqual(AnomalyReason(statusCode: 503).title, "Server error")
        XCTAssertEqual(AnomalyReason(statusCode: 404), .slow)
        XCTAssertEqual(AnomalyReason(statusCode: 200).title, "Slow for this host")
    }

    func testStats() {
        let stats = AnomalyStats.make(flaggedStatusCodes: [500, 200, 502], analyzed: 64)
        XCTAssertEqual(stats, AnomalyStats(flagged: 3, slow: 1, serverErrors: 2, analyzed: 64))
        XCTAssertFalse(stats.isHealthy)
        XCTAssertTrue(AnomalyStats.make(flaggedStatusCodes: [], analyzed: 0).isHealthy)
    }

    func testMedianOddEvenAndEmpty() {
        XCTAssertEqual(AnomalyBaseline.median([3, 1, 2]), 2)
        XCTAssertEqual(AnomalyBaseline.median([4, 1, 3, 2]), 2.5)
        XCTAssertEqual(AnomalyBaseline.median([]), 0)
    }

    func testMediansPerHost() {
        let medians = AnomalyBaseline.medians([("a", 0.1), ("a", 0.3), ("a", 0.2), ("b", 2), ("", 1)])
        XCTAssertEqual(medians["a"] ?? 0, 0.2, accuracy: 0.0001)
        XCTAssertEqual(medians["b"], 2)
        XCTAssertEqual(medians[""], 1)
    }

    func testComparisonFractions() {
        let slower = AnomalyComparison(latency: 2.84, usual: 0.248)
        XCTAssertEqual(slower.latencyFraction, 1)
        XCTAssertEqual(slower.usualFraction, 0.248 / 2.84, accuracy: 0.0001)
        let faster = AnomalyComparison(latency: 1, usual: 2)
        XCTAssertEqual(faster.latencyFraction, 0.5)
        XCTAssertEqual(faster.usualFraction, 1)
        XCTAssertEqual(AnomalyComparison(latency: 0, usual: 0), AnomalyComparison(latency: 0, usual: 0))
        XCTAssertEqual(AnomalyComparison(latency: 0, usual: 0).latencyFraction, 0)
    }
}
