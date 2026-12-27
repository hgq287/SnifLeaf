//
//  BenchmarkView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 7/7/25.
//
//  Latency and errors per category or per endpoint. From top to bottom: the controls,
//  four summary cards, the latency chart next to the latency distribution, and a table.
//

import SwiftUI
import SnifLeafCore
import SnifLeafDomain

public enum BenchmarkDimension: String, CaseIterable, Identifiable {
    case category = "Category"
    case endpoint = "Endpoint"
    
    public var id: String { self.rawValue }
}

public enum TimeRange: String, CaseIterable, Identifiable {
    case last1Hour = "Last Hour"
    case last6Hours = "Last 6 Hours"
    case last24Hours = "Last 24 Hours"
    case last7Days = "Last 7 Days"
    case allTime = "All Time"
    
    public var id: String { self.rawValue }
    
    func startDate() -> Date? {
        let now = Date()
        switch self {
        case .last1Hour:
            return Calendar.current.date(byAdding: .hour, value: -1, to: now)
        case .last6Hours:
            return Calendar.current.date(byAdding: .hour, value: -6, to: now)
        case .last24Hours:
            return Calendar.current.date(byAdding: .hour, value: -24, to: now)
        case .last7Days:
            return Calendar.current.date(byAdding: .day, value: -7, to: now)
        case .allTime:
            return nil
        }
    }
}

struct BenchmarkView: View {
    var onOpenAppCapture: (() -> Void)? = nil
    var onOpenProxyControl: (() -> Void)? = nil

    @EnvironmentObject var appState: AppState
    @Environment(\.theme) private var theme

    // The controls are kept between launches. AppState follows them and loads the data.
    @AppStorage(BenchmarkStorageKey.dimension) private var dimensionStored = BenchmarkDimension.category.rawValue
    @AppStorage(BenchmarkStorageKey.timeRange) private var timeRangeStored = TimeRange.last1Hour.rawValue

    /// Endpoints can be many, so the chart shows only the slowest ones. The table below it lists them all.
    static let endpointLimit = 20

    private var dimension: BenchmarkDimension { BenchmarkDimension(rawValue: dimensionStored) ?? .category }
    private var timeRange: TimeRange { TimeRange(rawValue: timeRangeStored) ?? .last1Hour }

    var body: some View {
        PageContainer {
            controls
            content
        }
        .onAppear {
            appState.selectedDimension = dimension
            appState.selectedTimeRange = timeRange
            appState.fetchBenchmarks()
        }
        // Loads right away, so the screen shows the loading state and never a short
        // "No Data" flash while the other dimension's rows are not loaded yet.
        .onChange(of: dimensionStored) {
            appState.selectedDimension = dimension
            appState.fetchBenchmarks()
        }
        .onChange(of: timeRangeStored) {
            appState.selectedTimeRange = timeRange
            appState.fetchBenchmarks()
        }
    }

    // MARK: - Controls

    private var controls: some View {
        HStack(spacing: 12) {
            InspectorSegmented(
                items: BenchmarkDimension.allCases.map { .init(option: $0, title: $0.rawValue) },
                selection: Binding(get: { dimension }, set: { dimensionStored = $0.rawValue }),
                accessibilityLabel: "Analyze by"
            )
            .fixedSize()

            Menu {
                ForEach(TimeRange.allCases) { range in
                    Button {
                        timeRangeStored = range.rawValue
                    } label: {
                        HStack {
                            Text(range.rawValue)
                            if range == timeRange {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(timeRange.rawValue)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.text1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.text3)
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(theme.bgRaised, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(theme.lineStrong, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("Time range: \(timeRange.rawValue)")

            Spacer(minLength: 8)

            if appState.isLoadingBenchmarks {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Loading")
            }
        }
    }

    // MARK: - Content

    private var rows: [BenchmarkRow] {
        switch dimension {
        case .category:
            return BenchmarkRow.sortedBySlowest(appState.categoryBenchmarks.map {
                .category($0.dimension, requestCount: $0.requestCount, averageSeconds: $0.avgLatency,
                          p95Seconds: $0.p95Latency, errorRate: $0.errorRate)
            })
        case .endpoint:
            return BenchmarkRow.sortedBySlowest(appState.endpointBenchmarks.map {
                .endpoint(url: $0.dimension, requestCount: $0.requestCount, averageSeconds: $0.avgLatency,
                          p95Seconds: $0.p95Latency, errorRate: $0.errorRate)
            })
        }
    }

    @ViewBuilder private var content: some View {
        let allRows = rows
        if let message = appState.benchmarkErrorMessage {
            emptyCard {
                PageErrorState(
                    title: "Could Not Load Benchmarks",
                    message: message,
                    technicalDetails: appState.benchmarkErrorDetail
                ) {
                    Button("Try Again") { appState.fetchBenchmarks() }
                        .buttonStyle(SnifLeafPrimaryButtonStyle())
                }
            }
        } else if allRows.isEmpty {
            emptyCard {
                if appState.isLoadingBenchmarks {
                    ProgressView().controlSize(.regular).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    PageEmptyState(
                        symbol: "chart.bar.xaxis",
                        title: "No Requests in This Time Range",
                        message: "Capture traffic with App Capture or Proxy Control, or switch the time range above to All Time."
                    ) {
                        HStack(spacing: 10) {
                            if let onOpenAppCapture {
                                Button("Open App Capture", action: onOpenAppCapture)
                                    .buttonStyle(SnifLeafPrimaryButtonStyle())
                            }
                            if let onOpenProxyControl {
                                Button("Proxy Control", action: onOpenProxyControl)
                                    .buttonStyle(SnifLeafSecondaryButtonStyle())
                            }
                        }
                    }
                }
            }
        } else {
            loaded(allRows)
        }
    }

    @ViewBuilder private func loaded(_ allRows: [BenchmarkRow]) -> some View {
        let isEndpoint = dimension == .endpoint
        let shown = isEndpoint ? Array(allRows.prefix(Self.endpointLimit)) : allRows
        let samples = appState.latencySamples
        let summary = BenchmarkSummary.make(latencies: samples.map(\.latency), statusCodes: samples.map(\.statusCode))
        let note = shown.count < allRows.count ? "The \(shown.count) slowest of \(allRows.count) endpoints" : nil

        summaryCards(summary)

        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                chart(shown, isEndpoint: isEndpoint, note: note)
                    .frame(minWidth: 460)
                    .frame(maxHeight: .infinity, alignment: .top)
                histogram(samples: samples, count: summary.requestCount)
                    .frame(width: 300)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 16) {
                chart(shown, isEndpoint: isEndpoint, note: note)
                histogram(samples: samples, count: summary.requestCount)
            }
        }

        BenchmarkTableCard(nameTitle: dimension.rawValue, rows: allRows)
    }

    private func summaryCards(_ summary: BenchmarkSummary) -> some View {
        let average = BenchmarkFormat.valueAndUnit(summary.averageMs)
        let p95 = BenchmarkFormat.valueAndUnit(summary.p95Ms)
        return HStack(spacing: 12) {
            StatCard(label: "Requests", value: String(summary.requestCount), note: timeRange.rawValue)
            StatCard(
                label: "Average latency", value: average.value, unit: average.unit,
                note: dimension == .category ? "All categories" : "All endpoints"
            )
            StatCard(label: "P95 latency", value: p95.value, unit: p95.unit, note: "95% were faster than this")
            StatCard(
                label: "Error rate", value: BenchmarkFormat.percent(summary.errorRate, decimals: 1), unit: "%",
                note: "Status 400 and above", tone: summary.isErrorRateHigh ? .bad : .normal
            )
        }
    }

    private func chart(_ rows: [BenchmarkRow], isEndpoint: Bool, note: String?) -> some View {
        BenchmarkLatencyChartCard(
            title: "Average latency by \(dimension.rawValue.lowercased())",
            rows: rows,
            isEndpoint: isEndpoint,
            note: note
        )
    }

    private func histogram(samples: [SnifLeafDomain.LatencySample], count: Int) -> some View {
        LatencyHistogramCard(buckets: LatencyHistogram.buckets(latencies: samples.map(\.latency)), requestCount: count)
    }

    private func emptyCard<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        PageCard(title: nil) {
            content()
        }
        .frame(minHeight: 360)
    }
}
