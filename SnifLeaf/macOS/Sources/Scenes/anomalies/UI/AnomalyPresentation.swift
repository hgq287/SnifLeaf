//
//  AnomalyPresentation.swift
//  SnifLeaf-macOS
//
//  The numbers behind the AI Anomaly Detection screen: why a request was flagged,
//  the usual latency for its host and the summary counts. Plain Foundation code
//  with no views, so it can be tested on its own.
//

import Foundation

/// Why a flagged request stands out. The model only says "unusual", so the screen
/// gives the most likely reason: a server error, or slow for its host otherwise.
enum AnomalyReason: Equatable {
    case serverError
    case slow

    init(statusCode: Int) {
        self = statusCode >= 500 ? .serverError : .slow
    }

    var title: String {
        switch self {
        case .serverError: return "Server error"
        case .slow: return "Slow for this host"
        }
    }
}

/// The counts in the status card at the top.
struct AnomalyStats: Equatable {
    let flagged: Int
    let slow: Int
    let serverErrors: Int
    let analyzed: Int

    var isHealthy: Bool { flagged == 0 }

    static func make(flaggedStatusCodes: [Int], analyzed: Int) -> AnomalyStats {
        let serverErrors = flaggedStatusCodes.filter { AnomalyReason(statusCode: $0) == .serverError }.count
        return AnomalyStats(
            flagged: flaggedStatusCodes.count,
            slow: flaggedStatusCodes.count - serverErrors,
            serverErrors: serverErrors,
            analyzed: analyzed
        )
    }
}

/// The usual latency for each host: the median of the analyzed requests to that host.
enum AnomalyBaseline {
    /// - Parameter samples: host and latency in seconds, one per analyzed request.
    ///   Requests without a host are grouped under an empty name.
    static func medians(_ samples: [(host: String, latency: Double)]) -> [String: Double] {
        Dictionary(grouping: samples, by: \.host).mapValues { group in median(group.map(\.latency)) }
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

/// How long the two bars in "Latency compared with usual" are, from 0 to 1.
/// The longer of the two fills the track.
struct AnomalyComparison: Equatable {
    let latencyFraction: Double
    let usualFraction: Double

    init(latency: Double, usual: Double) {
        let longest = max(latency, usual)
        guard longest > 0 else {
            latencyFraction = 0
            usualFraction = 0
            return
        }
        latencyFraction = latency / longest
        usualFraction = usual / longest
    }
}
