//
//  BenchmarkTable.swift
//  SnifLeaf-macOS
//
//  The numbers table under the charts on the Benchmarks screen.
//

import SwiftUI

struct BenchmarkTableCard: View {
    /// "Category" or "Endpoint", used as the first column title.
    let nameTitle: String
    let rows: [BenchmarkRow]

    private let numberWidth: CGFloat = 116

    @Environment(\.theme) private var theme

    var body: some View {
        PageCard(title: nil) {
            // Lazy, because a long capture can have hundreds of endpoints.
            LazyVStack(spacing: 0, pinnedViews: []) {
                header
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    BenchmarkTableRow(row: row, isAlternate: index % 2 == 1, numberWidth: numberWidth, showsDivider: index < rows.count - 1)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(nameTitle) table")
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text(nameTitle).frame(maxWidth: .infinity, alignment: .leading)
            Text("Requests").frame(width: numberWidth, alignment: .trailing)
            Text("Avg Latency (ms)").frame(width: numberWidth, alignment: .trailing)
            Text("P95 Latency (ms)").frame(width: numberWidth, alignment: .trailing)
            Text("Error Rate (%)").frame(width: numberWidth, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(theme.text3)
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
        .accessibilityAddTraits(.isHeader)
    }
}

private struct BenchmarkTableRow: View {
    let row: BenchmarkRow
    let isAlternate: Bool
    let numberWidth: CGFloat
    let showsDivider: Bool

    @State private var isHovered = false
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            BenchmarkNameLabel(row: row)
                .frame(maxWidth: .infinity, alignment: .leading)
            number(String(row.requestCount), color: theme.text1)
            number(BenchmarkFormat.milliseconds(row.averageMs), color: theme.latencyTextColor(row.level))
            number(BenchmarkFormat.milliseconds(row.p95Ms), color: theme.text1)
            number(
                BenchmarkFormat.percent(row.errorRate, decimals: 2) + "%",
                color: row.errorRate > 0 ? theme.danger : theme.text3
            )
        }
        .font(.system(size: 12))
        .padding(.horizontal, 16)
        .frame(height: 26)
        .background(isHovered ? theme.bgHover : (isAlternate ? theme.bgRowAlt : Color.clear))
        .overlay(alignment: .bottom) {
            if showsDivider { Rectangle().fill(theme.hair).frame(height: 1) }
        }
        .onHover { isHovered = $0 }
        .help(row.id)
        .accessibilityElement(children: .combine)
    }

    private func number(_ text: String, color: Color) -> some View {
        Text(verbatim: text)
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(width: numberWidth, alignment: .trailing)
    }
}
