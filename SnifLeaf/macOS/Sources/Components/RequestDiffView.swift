//
//  RequestDiffView.swift
//  SnifLeaf-macOS
//
//  Compares two captured requests side by side: status, latency, size, headers, and bodies.
//

import SwiftUI
import SnifLeafDomain

struct RequestDiffView: View {
    let left: SnifLeafDomain.LogEntry
    let candidates: [SnifLeafDomain.LogEntry]
    let loadFullEntry: (Int64) async -> SnifLeafDomain.LogEntry?

    @State private var selectedRightID: Int64?
    @State private var rightFull: SnifLeafDomain.LogEntry?
    @State private var section: DiffSection = .responseBody
    @State private var showOnlyChanges = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    enum DiffSection: String, CaseIterable, Identifiable {
        case responseBody = "Response Body"
        case requestBody = "Request Body"
        case responseHeaders = "Response Headers"
        case requestHeaders = "Request Headers"

        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Compare Requests")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.text1)
                    Text("Differences are highlighted. Baseline: \(left.method.uppercased()) \(left.host ?? "")\(left.path ?? "")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.text2)
                        .lineLimit(1)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 10) {
                Text("Compare with:")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)

                Picker("Compare with", selection: $selectedRightID) {
                    Text("Choose a request...").tag(Optional<Int64>.none)
                    ForEach(otherCandidates) { entry in
                        if let id = entry.id {
                            Text("#\(id) \(entry.method.uppercased()) \(entry.statusCode) \(entry.path ?? entry.url)")
                                .tag(Optional(id))
                        }
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 420)

                Spacer()

                Toggle("Only changes", isOn: $showOnlyChanges)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
            }

            if let right = rightFull {
                let diff = RequestDiffEngine.compare(left: left, right: right)
                metricsSummary(diff)

                Picker("Section", selection: $section) {
                    ForEach(DiffSection.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Group {
                    switch section {
                    case .requestHeaders:
                        headerDiffList(diff.requestHeaderDiffs)
                    case .responseHeaders:
                        headerDiffList(diff.responseHeaderDiffs)
                    case .requestBody:
                        bodyDiffList(diff.requestBodyDiff, truncated: diff.bodiesTruncated)
                    case .responseBody:
                        bodyDiffList(diff.responseBodyDiff, truncated: diff.bodiesTruncated)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
                Text("Select another request above to compare status, latency, headers, and bodies.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.text2)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            }
        }
        .padding(20)
        .frame(width: 780, height: 620)
        .background(theme.bgRaised)
        .onAppear {
            if selectedRightID == nil, let first = otherCandidates.first?.id {
                selectedRightID = first
            }
        }
        .task(id: selectedRightID) {
            guard let id = selectedRightID else {
                rightFull = nil
                return
            }
            rightFull = await loadFullEntry(id) ?? candidates.first(where: { $0.id == id })
        }
    }

    private var otherCandidates: [SnifLeafDomain.LogEntry] {
        candidates.filter { $0.id != left.id }
    }

    private func metricsSummary(_ diff: RequestDiffResult) -> some View {
        HStack(spacing: 16) {
            metricPill(
                label: "Status",
                value: "\(diff.leftStatus) -> \(diff.rightStatus)",
                changed: diff.leftStatus != diff.rightStatus
            )
            metricPill(
                label: "Latency Delta",
                value: String(format: "%+.0f ms", diff.latencyDeltaSeconds * 1000),
                changed: abs(diff.latencyDeltaSeconds) >= 0.001
            )
            metricPill(
                label: "Request Size",
                value: formatByteDelta(diff.requestSizeDeltaBytes),
                changed: diff.requestSizeDeltaBytes != 0
            )
            metricPill(
                label: "Response Size",
                value: formatByteDelta(diff.responseSizeDeltaBytes),
                changed: diff.responseSizeDeltaBytes != 0
            )
            Spacer()
        }
    }

    private func metricPill(label: String, value: String, changed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(theme.text3)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(changed ? theme.warn : theme.text1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minWidth: 108, alignment: .leading)
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(changed ? theme.warn.opacity(0.45) : theme.line, lineWidth: 1))
    }

    private func headerDiffList(_ rows: [HeaderDiffRow]) -> some View {
        let filtered = showOnlyChanges ? rows.filter { $0.kind != .unchanged } : rows
        return ScrollView {
            if filtered.isEmpty {
                Text("No header differences.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text3)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(filtered) { row in
                        HStack(alignment: .top, spacing: 10) {
                            Text(badgeSymbol(row.kind))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(badgeColor(row.kind))
                                .frame(width: 14)
                            Text(row.name)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(theme.text1)
                                .frame(width: 180, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                if let leftValue = row.leftValue {
                                    Text(leftValue)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(row.kind == .removed || row.kind == .changed ? theme.errorText : theme.text2)
                                }
                                if row.kind == .added || row.kind == .changed, let rightValue = row.rightValue {
                                    Text(rightValue)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.ok)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(rowBackground(row.kind), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(8)
            }
        }
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line, lineWidth: 1))
    }

    private func bodyDiffList(_ lines: [BodyDiffLine], truncated: Bool) -> some View {
        let filtered = showOnlyChanges ? lines.filter { $0.kind != .unchanged } : lines
        return ScrollView {
            if filtered.isEmpty {
                Text("No body differences.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text3)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if truncated {
                        Text("Showing the first \(RequestDiffEngine.maxDiffLines) lines of large bodies.")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.text3)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                    }
                    ForEach(filtered) { line in
                        HStack(spacing: 8) {
                            Text(badgeSymbol(line.kind))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(badgeColor(line.kind))
                                .frame(width: 12)
                            Text(line.text)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.text1)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(rowBackground(line.kind))
                    }
                }
                .padding(6)
            }
        }
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line, lineWidth: 1))
    }

    private func badgeSymbol(_ kind: DiffChangeKind) -> String {
        switch kind {
        case .added: return "+"
        case .removed: return "-"
        case .changed: return "~"
        case .unchanged: return " "
        }
    }

    private func badgeColor(_ kind: DiffChangeKind) -> Color {
        switch kind {
        case .added: return theme.ok
        case .removed: return theme.errorText
        case .changed: return theme.warn
        case .unchanged: return theme.text3
        }
    }

    private func rowBackground(_ kind: DiffChangeKind) -> Color {
        switch kind {
        case .added: return theme.ok.opacity(0.10)
        case .removed: return theme.errorText.opacity(0.10)
        case .changed: return theme.warn.opacity(0.10)
        case .unchanged: return Color.clear
        }
    }

    private func formatByteDelta(_ delta: Int) -> String {
        if delta == 0 { return "0 B" }
        let prefix = delta > 0 ? "+" : "-"
        return prefix + ByteCountFormatter.string(fromByteCount: Int64(abs(delta)), countStyle: .file)
    }
}
