//
//  InspectorSectionViews.swift
//  SnifLeaf-macOS
//
//  The building blocks of the inspector, styled like the design: foldable sections,
//  key and value lists, header tables, the segmented control and the code block.
//

import SwiftUI
import AppKit

// MARK: - Foldable section

/// A section with an uppercase title that folds when the title is clicked.
/// The folded state lives outside, so it can be saved between launches.
struct InspectorDisclosure<Content: View, Aside: View>: View {
    let title: String
    var count: Int? = nil
    let isCollapsed: Bool
    let onToggle: () -> Void
    @ViewBuilder var aside: () -> Aside
    @ViewBuilder var content: () -> Content

    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(theme.text3)
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                    Text(title.uppercased())
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(isHovered ? theme.text1 : theme.text2)
                    if let count {
                        Text(verbatim: String(count))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.text3)
                    }
                    Spacer(minLength: 8)
                    aside()
                }
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .accessibilityLabel(title)
            .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
            .accessibilityHint(isCollapsed ? "Shows this section" : "Hides this section")

            if !isCollapsed {
                content()
                    .padding(.bottom, 16)
            }
        }
    }
}

extension InspectorDisclosure where Aside == EmptyView {
    init(
        title: String,
        count: Int? = nil,
        isCollapsed: Bool,
        onToggle: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(title: title, count: count, isCollapsed: isCollapsed, onToggle: onToggle, aside: { EmptyView() }, content: content)
    }
}

// MARK: - Key and value list

/// One row of the Summary list: a dim label on the left, a selectable value on the right.
struct InspectorKeyValueRow<Value: View>: View {
    let label: String
    var showsDivider = true
    @ViewBuilder var value: () -> Value

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(theme.text3)
                .frame(width: 96, alignment: .leading)
            value()
                .font(.system(size: 12))
                .foregroundStyle(theme.text1)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle().fill(theme.line).frame(height: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Header and query tables

/// Header names and values in two monospaced columns. Shows "None" when empty.
struct InspectorFieldTable: View {
    let fields: [InspectorField]

    @Environment(\.theme) private var theme

    var body: some View {
        if fields.isEmpty {
            InspectorNoneNote(text: "None")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(fields) { field in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(field.name)
                            .foregroundStyle(theme.text2)
                            .frame(width: 130, alignment: .leading)
                        Text(field.value)
                            .foregroundStyle(theme.text1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) {
                        if field.id != fields.last?.id {
                            Rectangle().fill(theme.line).frame(height: 1)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// A quiet dashed box for "nothing here" messages.
struct InspectorNoneNote: View {
    let text: String

    @Environment(\.theme) private var theme

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(theme.text3)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(14)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
    }
}

/// A small label with a border, for the traffic category and the content type.
struct InspectorBadge: View {
    let text: String

    @Environment(\.theme) private var theme

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.2)
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(theme.text2)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(theme.bgRaised2, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(theme.line, lineWidth: 1))
    }
}

// MARK: - Segmented control

/// The segmented control of the design. Used for the tabs (full width, with counts)
/// and for Pretty and Raw (compact).
struct InspectorSegmented<Option: Hashable>: View {
    struct Item {
        let option: Option
        let title: String
        var count: Int? = nil
    }

    let items: [Item]
    @Binding var selection: Option
    var fillsWidth = false
    var compact = false
    var accessibilityLabel: String

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.option) { item in
                let isOn = item.option == selection
                Button {
                    selection = item.option
                } label: {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .foregroundStyle(isOn ? theme.text1 : theme.text2)
                            .lineLimit(1)
                            .layoutPriority(1)
                        if let count = item.count {
                            Text(verbatim: String(count))
                                .font(.system(size: 10.5))
                                .monospacedDigit()
                                .foregroundStyle(theme.text3)
                        }
                    }
                    .font(.system(size: compact ? 11 : 12, weight: .medium))
                    // Full width segments are narrow in a small inspector, so they get less padding.
                    .padding(.horizontal, compact ? 9 : (fillsWidth ? 6 : 12))
                    .frame(maxWidth: fillsWidth ? .infinity : nil)
                    .frame(height: compact ? 20 : 22)
                    .background {
                        if isOn {
                            RoundedRectangle(cornerRadius: 5)
                                .fill(theme.bgSegOn)
                                .shadow(color: .black.opacity(theme.colorScheme == .dark ? 0.3 : 0.12), radius: 1, y: 1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.count.map { "\(item.title), \($0)" } ?? item.title)
                .accessibilityAddTraits(isOn ? [.isSelected] : [])
            }
        }
        .padding(2)
        .background(theme.bgSeg, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Code block

/// Body text with line numbers. JSON gets the design's syntax colors.
/// Lines wrap instead of scrolling sideways, like the design.
struct InspectorCodeBlock: View {
    let text: String
    let colorsJSON: Bool

    @Environment(\.theme) private var theme

    private var lines: [Substring] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
    }

    var body: some View {
        let lines = self.lines
        // Wide enough for the longest line number. Numbers are written without
        // grouping, so 1500 stays "1500" and not "1.500" in some regions.
        let numberWidth = CGFloat(String(lines.count).count) * 7.5 + 4

        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: String(index + 1))
                        .foregroundStyle(theme.text4)
                        .frame(width: numberWidth, alignment: .trailing)
                        .accessibilityHidden(true)
                    Text(attributed(lines[index]))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .lineSpacing(3)
        .textSelection(.enabled)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line, lineWidth: 1))
    }

    private func attributed(_ line: Substring) -> AttributedString {
        guard colorsJSON else { return AttributedString(String(line)) }
        var result = AttributedString()
        for token in JSONSyntax.tokens(in: String(line)) {
            var part = AttributedString(token.text)
            part.foregroundColor = color(for: token.kind)
            result += part
        }
        return result
    }

    private func color(for kind: JSONSyntax.Kind) -> Color {
        switch kind {
        case .key: return theme.codeK
        case .string: return theme.codeS
        case .number: return theme.codeN
        case .literal: return theme.codeB
        case .punctuation: return theme.text3
        case .plain: return theme.text1
        }
    }
}

// MARK: - Body section

/// The body of a request or response: a tool row (type, size, Pretty and Raw, Copy)
/// and the text, or a note for empty and binary bodies.
struct InspectorBodySection: View {
    let title: String
    let section: InspectorSection
    /// Nil while the body is still being prepared.
    let preview: BodyPreview?
    /// Raw bytes for image preview and download.
    var rawData: Data? = nil
    /// The whole body, for Copy. Read only when the button is pressed.
    let fullText: () -> String?
    var onDownload: (() -> Void)? = nil
    @Binding var mode: BodyDisplayMode
    @Binding var collapse: InspectorCollapseState

    @Environment(\.theme) private var theme

    var body: some View {
        InspectorDisclosure(
            title: title,
            isCollapsed: collapse.isCollapsed(section),
            onToggle: { collapse.toggle(section) },
            aside: { aside },
            content: { content }
        )
    }

    // The size is shown in the title row only for binary bodies, like the design.
    @ViewBuilder private var aside: some View {
        if let preview, preview.kind == .binary {
            Text(LogTableFormat.bytes(preview.byteCount))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.text3)
        }
    }

    @ViewBuilder private var content: some View {
        if let preview {
            switch preview.kind {
            case .empty:
                InspectorNoneNote(text: "No \(title)")
            case .binary:
                binaryView(for: preview)
            case .text, .json:
                VStack(alignment: .leading, spacing: 8) {
                    tools(for: preview)
                    if preview.hasFormFields && mode == .pretty {
                        InspectorFieldTable(
                            fields: preview.formFields.enumerated().map { InspectorField(name: $0.element.name, value: $0.element.value, position: $0.offset) }
                        )
                    } else {
                        InspectorCodeBlock(
                            text: preview.text(pretty: mode == .pretty),
                            colorsJSON: preview.kind == .json && mode == .pretty
                        )
                        if preview.isTruncated {
                            Text("Showing the start of a long body. Copy copies all of it.")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.text3)
                        }
                    }
                }
            }
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity)
                .padding(12)
        }
    }

    private func tools(for preview: BodyPreview) -> some View {
        HStack(spacing: 6) {
            // Parameters like "; charset=utf-8" are left out to save room. The tooltip has the full type.
            InspectorBadge(text: preview.mediaType ?? "text/plain")
                .help(preview.contentType ?? "No Content-Type header")
                .minimumScaleFactor(0.8)
                .layoutPriority(-1)
            Text(LogTableFormat.bytes(preview.byteCount))
                .font(.system(size: 11))
                .foregroundStyle(theme.text3)
                .fixedSize()
            if let summary = preview.jsonSummary {
                Text(summary)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.text3)
                    .fixedSize()
            } else if preview.hasFormFields {
                Text("\(preview.formFields.count) fields")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.text3)
                    .fixedSize()
            }
            Spacer(minLength: 4)
            if preview.hasPrettyForm || preview.hasFormFields {
                InspectorSegmented(
                    items: BodyDisplayMode.allCases.map { .init(option: $0, title: $0.title) },
                    selection: $mode,
                    compact: true,
                    accessibilityLabel: "Body format"
                )
                .fixedSize()
            }
            if let onDownload {
                Button(action: onDownload) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.text2)
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Download body")
                .accessibilityLabel("Download \(title)")
            }
            Button {
                guard let text = fullText() else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text2)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copy body")
            .accessibilityLabel("Copy \(title)")
        }
    }
}


private extension InspectorBodySection {
    @ViewBuilder
    func binaryView(for preview: BodyPreview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                InspectorBadge(text: preview.mediaType ?? "application/octet-stream")
                Text(LogTableFormat.bytes(preview.byteCount))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.text3)
                Spacer()
                if let onDownload {
                    Button(action: onDownload) {
                        Label("Download", systemImage: "arrow.down.circle")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            if preview.isImage, let rawData, let image = NSImage(data: rawData) {
                VStack(alignment: .leading, spacing: 6) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 240)
                        .padding(8)
                        .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line, lineWidth: 1))
                    Text("\(Int(image.size.width)) x \(Int(image.size.height)) px")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.text3)
                }
            } else {
                InspectorNoneNote(text: "Binary content (\(preview.contentType ?? "unknown type")). A preview is not shown.")
            }
        }
    }
}
