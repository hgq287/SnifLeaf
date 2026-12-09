//
//  StatusBarView.swift
//  SnifLeaf-macOS
//
//  The bar along the bottom of the window: how many requests are stored,
//  how many fall in each status class, and the average latency.
//

import SwiftUI
import SnifLeafDomain

struct StatusBarView: View {
    @ObservedObject var traffic: TrafficSummaryInteractor
    @Environment(\.theme) private var theme

    var body: some View {
        let summary = traffic.summary

        HStack(spacing: 16) {
            item {
                number(summary.totalCount)
                Text("captured")
            }
            statusItem("2xx", count: summary.successCount, color: theme.ok)
            statusItem("3xx", count: summary.redirectCount, color: theme.warn)
            statusItem("4xx", count: summary.clientErrorCount, color: theme.danger)
            statusItem("5xx", count: summary.serverErrorCount, color: theme.server)
            item {
                Text("Average")
                Text("\(Int((summary.averageLatency * 1000).rounded())) ms")
                    .fontWeight(.medium)
                    .monospacedDigit()
                    .foregroundStyle(theme.text2)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .foregroundStyle(theme.text3)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 24)
        .frame(maxWidth: .infinity)
        .background(theme.statusbarBg)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(theme.line)
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }

    private func item<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 5) { content() }
    }

    private func number(_ value: Int) -> some View {
        Text(value.formatted())
            .fontWeight(.medium)
            .monospacedDigit()
            .foregroundStyle(theme.text2)
    }

    private func statusItem(_ label: String, count: Int, color: Color) -> some View {
        item {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
            number(count)
        }
        .help(label)
    }
}
