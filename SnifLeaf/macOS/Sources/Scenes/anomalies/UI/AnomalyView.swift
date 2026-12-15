//
//  AnomalyView.swift
//  SnifLeaf-macOS
//
//  The AI Anomaly Detection screen: a status card with the counts, then the list of
//  requests the on-device model flagged, each compared with the usual latency for its host.
//

import SwiftUI
import SnifLeafDomain

struct AnomalyView: View {
    @EnvironmentObject var interactor: AnomaliesInteractor
    @Environment(\.theme) private var theme

    /// Long lists are cut, so the screen stays quick.
    static let displayLimit = 100

    var body: some View {
        let stats = AnomalyStats.make(
            flaggedStatusCodes: interactor.anomalies.map(\.statusCode),
            analyzed: interactor.analyzedCount
        )
        PageContainer {
            AnomalyStatusCard(stats: stats, isModelUnavailable: interactor.isModelUnavailable)
            listCard
            footNote
        }
        .onAppear { interactor.refresh() }
    }

    private var listCard: some View {
        let shown = Array(interactor.anomalies.prefix(Self.displayLimit))
        return PageCard(title: "Detected Anomalies", count: interactor.anomalies.count, trailing: {
            if interactor.anomalies.count > shown.count {
                Text("Showing the first \(shown.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
            }
        }) {
            if shown.isEmpty {
                Text(interactor.isAnalyzing ? "Checking recent requests..." : "No unusual activity found.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
                    .frame(maxWidth: .infinity)
                    .padding(28)
            } else {
                AnomalyTable(entries: shown, usualLatencyByHost: interactor.usualLatencyByHost)
            }
        }
    }

    private var footNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 11))
            Text("\u{201C}Usual\u{201D} is the median latency for the same host among the \(interactor.analyzedCount) newest requests. Flags come from the on-device model.")
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 11))
        .foregroundStyle(theme.text3)
        .padding(.horizontal, 4)
    }
}

// MARK: - Status card

private struct AnomalyStatusCard: View {
    let stats: AnomalyStats
    let isModelUnavailable: Bool

    @Environment(\.theme) private var theme

    private var tint: Color { isHealthy ? theme.accentText : theme.danger }
    private var isHealthy: Bool { stats.isHealthy && !isModelUnavailable }

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(tint.opacity(0.1))
                Circle().strokeBorder(tint.opacity(0.3), lineWidth: 1)
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(tint)
            }
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            HStack(spacing: 0) {
                stat(stats.flagged, "Flagged", first: true)
                stat(stats.slow, "Slow")
                stat(stats.serverErrors, "Server errors")
                stat(stats.analyzed, "Analyzed")
            }
            .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
    }

    private var symbol: String {
        if isModelUnavailable { return "exclamationmark.octagon" }
        return stats.isHealthy ? "checkmark" : "exclamationmark.triangle"
    }

    private var title: String {
        if isModelUnavailable { return "Model Not Available" }
        return stats.isHealthy ? "Performance Optimal" : "Anomalies Detected"
    }

    private var message: String {
        if isModelUnavailable { return "The anomaly model could not be loaded, so recent traffic was not checked." }
        return stats.isHealthy
            ? "No unusual activity found in recent traffic."
            : "Some requests were much slower than usual for their host, or failed on the server."
    }

    private func stat(_ value: Int, _ label: String, first: Bool = false) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(verbatim: String(value))
                .font(.system(size: 20, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(theme.text1)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(theme.text3)
        }
        .padding(.leading, first ? 0 : 22)
        .overlay(alignment: .leading) {
            if !first { Rectangle().fill(theme.line).frame(width: 1) }
        }
        .padding(.leading, first ? 0 : 22)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Table

/// The flagged requests. On narrow windows the request size column is left out.
private struct AnomalyTable: View {
    let entries: [SnifLeafDomain.LogEntry]
    let usualLatencyByHost: [String: Double]

    @State private var width: CGFloat = 1000
    @Environment(\.theme) private var theme

    private var isCompact: Bool { width < 820 }

    var body: some View {
        VStack(spacing: 0) {
            header
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                AnomalyRow(
                    entry: entry,
                    usualLatency: usualLatencyByHost[entry.host ?? ""] ?? 0,
                    isCompact: isCompact,
                    showsDivider: index < entries.count - 1
                )
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var header: some View {
        AnomalyColumns(isCompact: isCompact) {
            Text("Method")
        } endpoint: {
            Text("Endpoint")
        } reason: {
            Text("Reason")
        } comparison: {
            Text("Latency compared with usual")
        } request: {
            Text("Request")
        } status: {
            Text("Status")
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(theme.text3)
        .lineLimit(1)
        .frame(height: 30)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
        .accessibilityAddTraits(.isHeader)
    }
}

/// The column widths, shared by the header and the rows so they always line up.
private struct AnomalyColumns<Method: View, Endpoint: View, Reason: View, Comparison: View, Request: View, Status: View>: View {
    let isCompact: Bool
    @ViewBuilder let method: () -> Method
    @ViewBuilder let endpoint: () -> Endpoint
    @ViewBuilder let reason: () -> Reason
    @ViewBuilder let comparison: () -> Comparison
    @ViewBuilder let request: () -> Request
    @ViewBuilder let status: () -> Status

    var body: some View {
        HStack(spacing: 12) {
            method().frame(width: 56, alignment: .leading)
            endpoint().frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
            reason().frame(width: 132, alignment: .leading)
            comparison().frame(width: isCompact ? 190 : 240, alignment: .leading)
            if !isCompact {
                request().frame(width: 70, alignment: .trailing)
            }
            status().frame(width: 54, alignment: .trailing)
        }
        .padding(.horizontal, 16)
    }
}

private struct AnomalyRow: View {
    let entry: SnifLeafDomain.LogEntry
    /// Seconds. Zero when the host has no other requests to compare with.
    let usualLatency: Double
    let isCompact: Bool
    let showsDivider: Bool

    @State private var isHovered = false
    @Environment(\.theme) private var theme

    var body: some View {
        let reason = AnomalyReason(statusCode: entry.statusCode)
        AnomalyColumns(isCompact: isCompact) {
            Text(verbatim: entry.method)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.methodColor(entry.method))
        } endpoint: {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: entry.path.flatMap { $0.isEmpty ? nil : $0 } ?? "/")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(theme.text1)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: "\(entry.host ?? "Unknown host") \u{00B7} \(timeText)")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
                    .lineLimit(1)
            }
            .help(entry.url)
        } reason: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).frame(width: 6, height: 6)
                Text(reason.title).lineLimit(1)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(reason == .serverError ? theme.server : theme.latSlowText)
        } comparison: {
            comparison
        } request: {
            Text(verbatim: LogTableFormat.bytes(entry.requestSize))
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(theme.text2)
        } status: {
            HStack(spacing: 6) {
                Circle().frame(width: 6, height: 6)
                Text(verbatim: String(entry.statusCode))
            }
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(theme.statusColor(entry.statusCode))
        }
        .frame(minHeight: 56)
        .background(isHovered ? theme.bgHover : Color.clear)
        .overlay(alignment: .bottom) {
            if showsDivider { Rectangle().fill(theme.line).frame(height: 1) }
        }
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
    }

    private var timeText: String {
        let time = LogTableFormat.time(entry.timestamp)
        return time.clock + time.milliseconds
    }

    // This request's latency over the usual one for its host, as two bars.
    private var comparison: some View {
        let sizes = AnomalyComparison(latency: entry.latency, usual: usualLatency)
        let level = BenchmarkLatencyLevel(milliseconds: entry.latency * 1000)
        return VStack(alignment: .leading, spacing: 5) {
            comparisonRow(fraction: sizes.latencyFraction, color: theme.barColor(level),
                          text: LogTableFormat.latency(entry.latency), textColor: theme.text1)
            comparisonRow(fraction: sizes.usualFraction, color: theme.text4,
                          text: "\(LogTableFormat.latency(usualLatency)) usual", textColor: theme.text3)
        }
    }

    private func comparisonRow(fraction: Double, color: Color, text: String, textColor: Color) -> some View {
        HStack(spacing: 8) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.track)
                    Capsule().fill(color).frame(width: max(0, proxy.size.width * fraction))
                }
            }
            .frame(height: 4)
            Text(verbatim: text)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(textColor)
                .lineLimit(1)
                .frame(width: 92, alignment: .leading)
        }
    }
}
