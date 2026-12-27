//
//  LogDetailView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 12/6/25.
//
//  The inspector on the right of Live Logs. From top to bottom:
//  method and status, the URL, a strip of facts (time, duration, sizes),
//  the tabs, then foldable sections for the chosen tab.
//

import SwiftUI
import AppKit
import SnifLeafDomain

struct LogDetailView: View {
    let log: SnifLeafDomain.LogEntry
    /// The chosen tab. Owned by the list, so it stays the same when another row is selected.
    @Binding var tab: InspectorTab
    var onCopyAsCurl: (() -> Void)? = nil
    var onExport: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var onReplay: (() -> Void)? = nil
    var onDuplicate: (() -> Void)? = nil
    var onCompare: (() -> Void)? = nil

    @Environment(\.theme) private var theme

    // Folded sections and the body format are kept between launches.
    @AppStorage(InspectorStorageKey.collapsedSections) private var collapsedStored = ""
    @AppStorage(InspectorStorageKey.bodyMode) private var bodyModeStored = BodyDisplayMode.pretty.rawValue

    // Bodies can be large, so they are prepared off the main thread once per log.
    @State private var bodies: PreparedBodies?

    private var requestHeaders: [InspectorField] { InspectorFormatting.fields(fromJSON: log.requestHeaders) }
    private var responseHeaders: [InspectorField] { InspectorFormatting.fields(fromJSON: log.responseHeaders) }
    private var queryParameters: [InspectorField] { InspectorFormatting.fields(fromJSON: log.queryParams) }

    var body: some View {
        VStack(spacing: 0) {
            InspectorHeader(log: log)
                .padding(.horizontal, 16)
                .padding(.top, 14)

            if onCopyAsCurl != nil || onExport != nil || onDelete != nil || onReplay != nil || onDuplicate != nil || onCompare != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if let onReplay {
                            Button(action: onReplay) {
                                Label("Replay", systemImage: "arrow.clockwise")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        if let onDuplicate {
                            Button(action: onDuplicate) {
                                Label("Duplicate", systemImage: "plus.square.on.square")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        if let onCompare {
                            Button(action: onCompare) {
                                Label("Diff", systemImage: "arrow.left.arrow.right")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        if let onCopyAsCurl {
                            Button(action: onCopyAsCurl) {
                                Label("cURL", systemImage: "doc.on.doc")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        if let onExport {
                            Button(action: onExport) {
                                Label("Export", systemImage: "square.and.arrow.up")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        if let onDelete {
                            Button(role: .destructive, action: onDelete) {
                                Label("Delete", systemImage: "trash")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 10)
            }

            InspectorSegmented(
                items: [
                    .init(option: .summary, title: InspectorTab.summary.title),
                    .init(option: .request, title: InspectorTab.request.title, count: requestHeaders.count),
                    .init(option: .response, title: InspectorTab.response.title, count: responseHeaders.count),
                ],
                selection: $tab,
                fillsWidth: true,
                accessibilityLabel: "Inspector tabs"
            )
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch tab {
                    case .summary: summary
                    case .request: request
                    case .response: response
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A new log starts at the top of the tab, not where the last one was scrolled to.
            .id(log.id)
        }
        .background(theme.bgWindow)
        .task(id: "\(log.id ?? -1)-\(log.requestBodyContent?.count ?? -1)-\(log.responseBodyContent?.count ?? -1)") {
            bodies = nil
            let request = log.requestBodyContent
            let response = log.responseBodyContent
            let requestType = InspectorFormatting.value(of: "Content-Type", in: requestHeaders)
            let responseType = InspectorFormatting.value(of: "Content-Type", in: responseHeaders)
            let prepared = await Task.detached(priority: .userInitiated) {
                PreparedBodies(
                    request: BodyPreview.make(data: request, contentType: requestType),
                    response: BodyPreview.make(data: response, contentType: responseType)
                )
            }.value
            guard !Task.isCancelled else { return }
            bodies = prepared
        }
    }

    // MARK: - Tabs

    @ViewBuilder private var summary: some View {
        if log.secretFindingsCount > 0 || !log.secretFindings.isEmpty {
            secretFindingsCard
                .padding(.top, 8)
                .padding(.bottom, 8)
        }
        disclosure("General Information", .general) {
            VStack(alignment: .leading, spacing: 0) {
                InspectorKeyValueRow(label: "URL") {
                    Text(log.url).font(.system(size: 12, design: .monospaced))
                }
                InspectorKeyValueRow(label: "Method") { Text(log.method) }
                InspectorKeyValueRow(label: "Status Code") {
                    Text(verbatim: "\(log.statusCode) \(InspectorFormatting.statusText(for: log.statusCode))")
                }
                InspectorKeyValueRow(label: "Host") { Text(log.host ?? "N/A") }
                InspectorKeyValueRow(label: "Path") {
                    Text(log.path ?? "N/A").font(.system(size: 12, design: .monospaced))
                }
                InspectorKeyValueRow(label: "Timestamp") {
                    Text(log.timestamp.formatted(date: .abbreviated, time: .standard))
                }
                InspectorKeyValueRow(label: "Latency") {
                    Text(String(format: "%.2f ms", log.latency * 1000))
                }
                if let appName = log.processName, !appName.isEmpty {
                    InspectorKeyValueRow(label: "Source App") {
                        if let pid = log.processId {
                            Text("\(appName) (PID \(pid))")
                        } else {
                            Text(appName)
                        }
                    }
                } else if let pid = log.processId {
                    InspectorKeyValueRow(label: "Source App") {
                        Text("PID \(pid)")
                    }
                }
                InspectorKeyValueRow(label: "Category", showsDivider: false) {
                    Text(log.trafficCategory.rawValue)
                }
            }
        }
        if !queryParameters.isEmpty {
            disclosure("Query Parameters", .summaryQuery, count: queryParameters.count) {
                InspectorFieldTable(fields: queryParameters)
            }
        }
    }

    @ViewBuilder private var request: some View {
        disclosure("Request Headers", .requestHeaders, count: requestHeaders.count) {
            InspectorFieldTable(fields: requestHeaders)
        }
        if !queryParameters.isEmpty {
            sectionDivider
            disclosure("Query Parameters", .requestQuery, count: queryParameters.count) {
                InspectorFieldTable(fields: queryParameters)
            }
        }
        sectionDivider
        InspectorBodySection(
            title: "Request Body Content",
            section: .requestBody,
            preview: bodies?.request,
            rawData: log.requestBodyContent,
            fullText: { BodyPreview.fullText(of: log.requestBodyContent) },
            onDownload: log.requestBodyContent.map { data in
                {
                    downloadBody(
                        data: data,
                        contentType: InspectorFormatting.value(of: "Content-Type", in: requestHeaders),
                        isRequest: true
                    )
                }
            },
            mode: bodyMode,
            collapse: collapse
        )
    }

    @ViewBuilder private var response: some View {
        disclosure("Response Headers", .responseHeaders, count: responseHeaders.count) {
            InspectorFieldTable(fields: responseHeaders)
        }
        sectionDivider
        InspectorBodySection(
            title: "Response Body Content",
            section: .responseBody,
            preview: bodies?.response,
            rawData: log.responseBodyContent,
            fullText: { BodyPreview.fullText(of: log.responseBodyContent) },
            onDownload: log.responseBodyContent.map { data in
                {
                    downloadBody(
                        data: data,
                        contentType: InspectorFormatting.value(of: "Content-Type", in: responseHeaders),
                        isRequest: false
                    )
                }
            },
            mode: bodyMode,
            collapse: collapse
        )
    }

    // MARK: Secret findings and Download

    private var secretFindingsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.shield.fill")
                    .foregroundStyle(theme.errorText)
                Text("Secret Findings (\(max(log.secretFindingsCount, log.secretFindings.count)))")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.text1)
            }
            Text("Matched patterns were redacted before saving when secret redaction is enabled.")
                .font(.system(size: 11))
                .foregroundStyle(theme.text2)

            ForEach(log.secretFindings) { finding in
                HStack(spacing: 8) {
                    Text(finding.severity.title.uppercased())
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(finding.severity == .high ? theme.errorText : theme.warn)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            (finding.severity == .high ? theme.errorText : theme.warn).opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(finding.ruleName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.text1)
                        Text("\(finding.location.title) • \(finding.maskedPreview)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.text3)
                    }
                    Spacer()
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.errorText.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.errorText.opacity(0.3), lineWidth: 1))
    }

    private func downloadBody(data: Data, contentType: String?, isRequest: Bool) {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = BodyDownloadHelper.suggestedFileName(
            urlString: log.url,
            contentType: contentType,
            isRequest: isRequest
        )
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: - Helpers

    private var sectionDivider: some View {
        Rectangle().fill(theme.line).frame(height: 1)
    }

    private func disclosure<Content: View>(
        _ title: String,
        _ section: InspectorSection,
        count: Int? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        InspectorDisclosure(
            title: title,
            count: count,
            isCollapsed: collapse.wrappedValue.isCollapsed(section),
            onToggle: { collapse.wrappedValue.toggle(section) },
            content: content
        )
    }

    // The saved strings, seen as typed values.
    private var collapse: Binding<InspectorCollapseState> {
        Binding(
            get: { InspectorCollapseState(stored: collapsedStored) },
            set: { collapsedStored = $0.stored }
        )
    }

    private var bodyMode: Binding<BodyDisplayMode> {
        Binding(
            get: { BodyDisplayMode(stored: bodyModeStored) },
            set: { bodyModeStored = $0.rawValue }
        )
    }
}

private struct PreparedBodies: Sendable {
    let request: BodyPreview
    let response: BodyPreview
}

// MARK: - Header

/// Method, status and category on one line, the URL under it, then the facts strip.
private struct InspectorHeader: View {
    let log: SnifLeafDomain.LogEntry

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(log.method)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.methodColor(log.method))
                HStack(spacing: 6) {
                    Circle()
                        .fill(theme.statusColor(log.statusCode))
                        .frame(width: 6, height: 6)
                    Text(verbatim: String(log.statusCode))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.statusColor(log.statusCode))
                }
                Text(InspectorFormatting.statusText(for: log.statusCode))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
                    .lineLimit(1)
                Spacer(minLength: 8)
                InspectorBadge(text: log.trafficCategory.rawValue)
            }
            .padding(.bottom, 8)
            .accessibilityElement(children: .combine)

            urlText
                .font(.system(size: 12.5, design: .monospaced))
                .lineLimit(3)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(log.url)
                .fixedSize(horizontal: false, vertical: true)

            InspectorFacts(log: log)
                .padding(.top, 12)
        }
    }

    // The scheme and the query are dimmer, so the host and path stand out.
    private var urlText: Text {
        let parts = InspectorFormatting.urlParts(log.url)
        return Text(parts.scheme).foregroundColor(theme.text3)
            + Text(parts.main).foregroundColor(theme.text1)
            + Text(parts.query).foregroundColor(theme.text3)
    }
}

/// Time, duration and the two sizes, shown once here and not repeated in the tabs.
private struct InspectorFacts: View {
    let log: SnifLeafDomain.LogEntry

    @Environment(\.theme) private var theme

    var body: some View {
        let time = LogTableFormat.time(log.timestamp)
        HStack(alignment: .top, spacing: 0) {
            // The time is the longest value, so it keeps its full width and the
            // other three share what is left.
            fact("Time", divider: false, fillsWidth: false) {
                Text(time.clock + time.milliseconds)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
            }
            .padding(.trailing, 12)
            fact("Duration") {
                Text(LogTableFormat.latency(log.latency))
                    .foregroundStyle(durationColor)
            }
            fact("Request") { Text(LogTableFormat.bytes(log.requestSize)) }
            fact("Response") { Text(LogTableFormat.bytes(log.responseSize)) }
        }
        .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
    }

    private var durationColor: Color {
        switch LogTableFormat.latencyClass(log.latency) {
        case .normal: return theme.text1
        case .slow: return theme.latSlowText
        case .verySlow: return theme.latVerySlowText
        }
    }

    private func fact<Value: View>(
        _ label: String,
        divider: Bool = true,
        fillsWidth: Bool = true,
        @ViewBuilder value: () -> Value
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(theme.text3)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            value()
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(theme.text1)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.leading, divider ? 8 : 0)
        .padding(.vertical, 9)
        .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
        .fixedSize(horizontal: !fillsWidth, vertical: false)
        .overlay(alignment: .leading) {
            if divider { Rectangle().fill(theme.line).frame(width: 1) }
        }
        .accessibilityElement(children: .combine)
    }
}
