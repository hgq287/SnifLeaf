//
//  BenchmarkCharts.swift
//  SnifLeaf-macOS
//
//  The two charts on the Benchmarks screen: average latency per category or endpoint,
//  and how all requests spread over latency buckets.
//
//  These are drawn with plain shapes instead of Swift Charts. The old Swift Charts
//  version gave every category its own color from a fixed list of known names, and
//  Charts stops the app when it meets a value outside that list (for example a
//  category saved by an older version, like "API"). Here the color means how slow
//  the latency is, so any name works.
//

import SwiftUI

extension Theme {
    /// Fill for bars of the given speed.
    func barColor(_ level: BenchmarkLatencyLevel) -> Color {
        switch level {
        case .normal: return latOk
        case .slow: return latSlow
        case .verySlow: return latVerySlow
        }
    }

    /// Text color for numbers of the given speed. Normal numbers use the usual text color.
    func latencyTextColor(_ level: BenchmarkLatencyLevel) -> Color {
        switch level {
        case .normal: return text1
        case .slow: return latSlowText
        case .verySlow: return latVerySlowText
        }
    }
}

// MARK: - Average latency chart

/// One bar per row for the average latency, with a thin mark for the P95.
struct BenchmarkLatencyChartCard: View {
    let title: String
    let rows: [BenchmarkRow]
    let isEndpoint: Bool
    /// Shown under the title row when not every row fits, for example the 20 slowest endpoints.
    var note: String? = nil

    @Environment(\.theme) private var theme

    var body: some View {
        let scale = BenchmarkRow.chartScale(for: rows)
        PageCard(title: title, trailing: { legend }) {
            VStack(alignment: .leading, spacing: 0) {
                if let note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.text3)
                        .padding(.bottom, 4)
                }
                ForEach(rows) { row in
                    barRow(row, scale: scale)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)
            // Grows to the height of the card next to it, so both cards line up.
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func barRow(_ row: BenchmarkRow, scale: Double) -> some View {
        HStack(spacing: 12) {
            BenchmarkNameLabel(row: row)
                .frame(width: isEndpoint ? 260 : 200, alignment: .leading)

            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.track)
                    Capsule()
                        .fill(theme.barColor(row.level))
                        .opacity(0.9)
                        .frame(width: max(2, width * min(row.averageMs / scale, 1)))
                    RoundedRectangle(cornerRadius: 1)
                        .fill(theme.text2)
                        .frame(width: 2, height: 14)
                        .offset(x: width * min(row.p95Ms / scale, 1) - 1)
                }
                .frame(height: 8)
                .frame(maxHeight: .infinity)
            }
            .frame(height: 14)

            Text(verbatim: BenchmarkFormat.short(row.averageMs))
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(theme.text2)
                .lineLimit(1)
                .frame(width: 64, alignment: .trailing)
        }
        .frame(height: 26)
        .help(row.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.host.map { "\(row.name) on \($0)" } ?? row.name)
        .accessibilityValue("Average \(BenchmarkFormat.short(row.averageMs)), P95 \(BenchmarkFormat.short(row.p95Ms))")
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                legendItem(theme.latOk, "Under 400 ms")
                legendItem(theme.latSlow, "400 ms to 1 s")
                legendItem(theme.latVerySlow, "Over 1 s")
                p95Item
            }
            HStack(spacing: 10) {
                legendItem(theme.latOk, "< 400 ms")
                legendItem(theme.latVerySlow, "> 1 s")
                p95Item
            }
            EmptyView()
        }
        .font(.system(size: 11))
        .foregroundStyle(theme.text3)
        .accessibilityElement(children: .combine)
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(text).lineLimit(1)
        }
        .fixedSize()
    }

    private var p95Item: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1).fill(theme.text2).frame(width: 2, height: 10)
            Text("P95")
        }
        .fixedSize()
    }
}

/// A category name, or an endpoint path in monospace with its host after it in a lighter color.
struct BenchmarkNameLabel: View {
    let row: BenchmarkRow

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let host = row.host {
                Text(verbatim: row.name)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(theme.text1)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                Text(verbatim: host)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text(verbatim: row.name)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text1)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }
}

// MARK: - Latency distribution

/// A column per latency bucket with the request count above it.
struct LatencyHistogramCard: View {
    let buckets: [LatencyHistogram.Bucket]
    let requestCount: Int

    /// Height of the tallest bar. The count and the label take the rest of the plot.
    private let barArea: CGFloat = 150

    @Environment(\.theme) private var theme

    var body: some View {
        let largest = max(buckets.map(\.count).max() ?? 0, 1)
        PageCard(title: "Latency distribution", trailing: {
            Text(requestCount == 1 ? "1 request" : "\(requestCount) requests")
                .font(.system(size: 11))
                .foregroundStyle(theme.text3)
        }) {
            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(buckets) { bucket in
                        column(bucket, largest: largest)
                    }
                }
                .frame(height: 210, alignment: .bottom)
                .padding(.horizontal, 16)
                .padding(.top, 16)

                Text("Upper bound of each bucket, in ms")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.text4)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                    .padding(.bottom, 12)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func column(_ bucket: LatencyHistogram.Bucket, largest: Int) -> some View {
        VStack(spacing: 4) {
            Text(verbatim: String(bucket.count))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.text2)
            UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                .fill(theme.barColor(bucket.level))
                .opacity(0.85)
                .frame(height: max(2, barArea * CGFloat(bucket.count) / CGFloat(largest)))
            Text(verbatim: bucket.label)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(theme.text3)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bucket.upperMs == nil ? "Over \(bucket.label.dropLast())" : "Up to \(bucket.label)\(bucket.upperMs! < 1000 ? " ms" : "")")
        .accessibilityValue(bucket.count == 1 ? "1 request" : "\(bucket.count) requests")
    }
}
