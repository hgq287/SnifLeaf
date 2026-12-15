//
//  BenchmarkPresentation.swift
//  SnifLeaf-macOS
//
//  The numbers behind the Benchmarks screen: table rows, the summary cards, the
//  latency distribution and how values are written. Plain Foundation code with no
//  views, so it can be tested on its own.
//
//  Latencies come from the database in seconds. Everything here works in milliseconds,
//  because that is what the screen shows.
//

import Foundation

/// How slow a latency is. The same limits as Live Logs: 400 ms and more is slow,
/// 1 s and more is very slow. Bars and numbers use the matching theme color.
enum BenchmarkLatencyLevel: Equatable {
    case normal, slow, verySlow

    init(milliseconds: Double) {
        if milliseconds >= 1000 {
            self = .verySlow
        } else if milliseconds >= 400 {
            self = .slow
        } else {
            self = .normal
        }
    }
}

// MARK: - Rows

/// One category or endpoint in the chart and the table.
struct BenchmarkRow: Identifiable, Equatable {
    /// The stored dimension text, which is unique within one fetch.
    let id: String
    /// The category name, or the endpoint path without its query.
    let name: String
    /// The endpoint host without "www.". Nil for categories.
    let host: String?
    let requestCount: Int
    let averageMs: Double
    let p95Ms: Double
    /// From 0 to 1.
    let errorRate: Double

    var level: BenchmarkLatencyLevel { BenchmarkLatencyLevel(milliseconds: averageMs) }

    /// A category row. Any stored text is shown as it is, even names the app no longer knows.
    static func category(
        _ name: String,
        requestCount: Int,
        averageSeconds: Double,
        p95Seconds: Double,
        errorRate: Double
    ) -> BenchmarkRow {
        let shown = name.trimmingCharacters(in: .whitespaces)
        return BenchmarkRow(
            id: name,
            name: shown.isEmpty ? "Unknown" : shown,
            host: nil,
            requestCount: requestCount,
            averageMs: averageSeconds * 1000,
            p95Ms: p95Seconds * 1000,
            errorRate: errorRate
        )
    }

    /// An endpoint row from a full URL, split into path and host for display.
    static func endpoint(
        url: String,
        requestCount: Int,
        averageSeconds: Double,
        p95Seconds: Double,
        errorRate: Double
    ) -> BenchmarkRow {
        let parts = endpointParts(url)
        return BenchmarkRow(
            id: url,
            name: parts.path,
            host: parts.host,
            requestCount: requestCount,
            averageMs: averageSeconds * 1000,
            p95Ms: p95Seconds * 1000,
            errorRate: errorRate
        )
    }

    /// "https://www.example.com/a/b?x=1" gives ("/a/b", "example.com").
    /// Text that is not a URL with a host is kept whole as the path.
    static func endpointParts(_ url: String) -> (path: String, host: String?) {
        guard let components = URLComponents(string: url), let host = components.host, !host.isEmpty else {
            return (url, nil)
        }
        let shortHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        return (path, shortHost)
    }

    /// Slowest first, like the design. Ties keep a stable order by name.
    static func sortedBySlowest(_ rows: [BenchmarkRow]) -> [BenchmarkRow] {
        rows.sorted { lhs, rhs in
            if lhs.averageMs != rhs.averageMs { return lhs.averageMs > rhs.averageMs }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// The value the chart bars are measured against: a little more than the largest
    /// P95, so the P95 marks never touch the right edge. Never zero.
    static func chartScale(for rows: [BenchmarkRow]) -> Double {
        let largest = rows.map { max($0.p95Ms, $0.averageMs) }.max() ?? 0
        return largest > 0 ? largest * 1.04 : 1
    }
}

// MARK: - Summary cards

/// The four cards at the top: requests, average latency, P95 latency and error rate.
/// Worked out from every request in the time range, not from the grouped rows.
struct BenchmarkSummary: Equatable {
    let requestCount: Int
    let averageMs: Double
    let p95Ms: Double
    /// From 0 to 1. Requests with status 400 and above count as errors.
    let errorRate: Double

    static let empty = BenchmarkSummary(requestCount: 0, averageMs: 0, p95Ms: 0, errorRate: 0)

    /// Above 10 percent the error rate card turns red.
    var isErrorRateHigh: Bool { errorRate > 0.1 }

    /// - Parameters:
    ///   - latencies: seconds, one per request.
    ///   - statusCodes: one per request, in any order.
    static func make(latencies: [Double], statusCodes: [Int]) -> BenchmarkSummary {
        guard !latencies.isEmpty else { return .empty }
        let milliseconds = latencies.map { $0 * 1000 }
        let average = milliseconds.reduce(0, +) / Double(milliseconds.count)
        let errors = statusCodes.filter { $0 >= 400 }.count
        return BenchmarkSummary(
            requestCount: latencies.count,
            averageMs: average,
            p95Ms: percentile95(milliseconds),
            errorRate: statusCodes.isEmpty ? 0 : Double(errors) / Double(statusCodes.count)
        )
    }

    /// The nearest rank P95, the same way the database code works it out for each group.
    static func percentile95(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let index = Int((0.95 * Double(sorted.count)).rounded(.up)) - 1
        return sorted[min(max(index, 0), sorted.count - 1)]
    }
}

// MARK: - Latency distribution

/// Requests counted into seven latency buckets that grow roughly by doubling.
enum LatencyHistogram {
    struct Bucket: Equatable, Identifiable {
        let lowerMs: Double
        /// Nil for the last bucket, which has no upper limit.
        let upperMs: Double?
        let count: Int

        var id: Double { lowerMs }

        /// The label under the bar: the upper limit, like "100" or "1 s", or "2 s+" for the last one.
        var label: String {
            guard let upperMs else { return "\(BenchmarkFormat.secondsLabel(lowerMs))+" }
            return upperMs >= 1000 ? BenchmarkFormat.secondsLabel(upperMs) : String(Int(upperMs))
        }

        /// The color is set by where the bucket starts, so the 400 ms to 1 s bucket is slow.
        var level: BenchmarkLatencyLevel { BenchmarkLatencyLevel(milliseconds: lowerMs) }
    }

    /// Upper limits in milliseconds. One more bucket holds everything above the last one.
    static let limits: [Double] = [50, 100, 200, 400, 1000, 2000]

    /// - Parameter latencies: seconds, one per request.
    static func buckets(latencies: [Double]) -> [Bucket] {
        var counts = Array(repeating: 0, count: limits.count + 1)
        for seconds in latencies {
            let ms = seconds * 1000
            let index = limits.firstIndex { ms < $0 } ?? limits.count
            counts[index] += 1
        }
        return counts.indices.map { index in
            Bucket(
                lowerMs: index == 0 ? 0 : limits[index - 1],
                upperMs: index < limits.count ? limits[index] : nil,
                count: counts[index]
            )
        }
    }
}

// MARK: - Text

enum BenchmarkFormat {
    /// For chart values: "965 ms" or "1.89 s".
    static func short(_ ms: Double) -> String {
        let parts = valueAndUnit(ms)
        return "\(parts.value) \(parts.unit)"
    }

    /// For the summary cards, which draw the unit smaller: ("413", "ms") or ("2.31", "s").
    static func valueAndUnit(_ ms: Double) -> (value: String, unit: String) {
        if ms >= 1000 { return (String(format: "%.2f", ms / 1000), "s") }
        return (String(Int(ms.rounded())), "ms")
    }

    /// For the table, which keeps two decimals in milliseconds: "1887.56".
    static func milliseconds(_ ms: Double) -> String {
        String(format: "%.2f", ms)
    }

    /// A 0 to 1 rate as a percent number without the sign, for example 0.234 gives "23.4".
    static func percent(_ rate: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", rate * 100)
    }

    /// "1 s", "2 s" or "1.5 s" for bucket labels.
    static func secondsLabel(_ ms: Double) -> String {
        let seconds = ms / 1000
        return seconds == seconds.rounded() ? "\(Int(seconds)) s" : String(format: "%.1f s", seconds)
    }
}

// MARK: - Saved choices

/// UserDefaults keys for the Benchmarks controls, so the screen opens the way it was left.
enum BenchmarkStorageKey {
    static let dimension = "Benchmarks.Dimension"
    static let timeRange = "Benchmarks.TimeRange"
}
