//
//  ProxyControlCards.swift
//  SnifLeaf-macOS
//
//  The cards on the Proxy Control screen: the status card with the Start and Stop
//  button, the console output, and the setup steps.
//

import SwiftUI

/// A card with an icon and a title in its header row.
struct ProxyPanel<Trailing: View, Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Spacer(minLength: 8)
                trailing()
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

extension ProxyPanel where Trailing == EmptyView {
    init(title: String, symbol: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, symbol: symbol, trailing: { EmptyView() }, content: content)
    }
}

// MARK: - Status

struct ProxyStatusCard: View {
    let isRunning: Bool
    let address: String
    let engine: String
    let toggle: () -> Void

    @Environment(\.theme) private var theme

    private var text: ProxyStatusText { ProxyStatusText(isRunning: isRunning, address: address) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                orb
                VStack(alignment: .leading, spacing: 3) {
                    Text(text.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(theme.text1)
                    Text(text.message)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)

            facts

            toggleButton
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            // A soft green glow in the corner while the proxy runs.
            if isRunning {
                Circle()
                    .fill(RadialGradient(colors: [theme.accent.opacity(0.10), .clear], center: .center, startRadius: 0, endRadius: 180))
                    .frame(width: 360, height: 360)
                    .offset(x: 60, y: -150)
                    .allowsHitTesting(false)
            }
        }
        .background(theme.bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
        .animation(.easeOut(duration: 0.3), value: isRunning)
    }

    private var orb: some View {
        Image(systemName: "checkmark.shield")
            .font(.system(size: 22, weight: .regular))
            .foregroundStyle(isRunning ? theme.accentText : theme.text3)
            .frame(width: 52, height: 52)
            .background(isRunning ? theme.accent.opacity(0.10) : theme.bgRaised2, in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isRunning ? theme.accent.opacity(0.35) : theme.lineStrong, lineWidth: 1)
            )
            .accessibilityHidden(true)
    }

    private var facts: some View {
        HStack(spacing: 1) {
            fact("Status", text.status, valueColor: isRunning ? theme.accentText : theme.text2)
            fact("Listening on", address, valueColor: theme.text1)
            fact("Engine", engine, valueColor: theme.text1)
        }
        .background(theme.line)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
    }

    private func fact(_ label: String, _ value: String, valueColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(theme.text3)
            Text(value)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.bgPage)
        .accessibilityElement(children: .combine)
    }

    private var toggleButton: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: isRunning ? "stop.fill" : "play.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(isRunning ? theme.danger : theme.accentInk)
                Text(text.buttonTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isRunning ? theme.text1 : theme.accentInk)
            }
            .padding(.horizontal, 16)
            .frame(height: 34)
            .background(isRunning ? theme.bgRaised2 : theme.accent, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isRunning ? theme.lineStrong : .clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(text.buttonTitle)
        .accessibilityLabel(text.buttonTitle)
    }
}

// MARK: - Console

struct ProxyConsoleCard: View {
    let lines: [ProxyConsoleLine]
    var height: CGFloat = 260

    @Environment(\.theme) private var theme

    var body: some View {
        ProxyPanel(title: "Console Output", symbol: "terminal") {
            Text(verbatim: lines.isEmpty ? "" : "\(lines.count) lines")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(theme.text3)
        } content: {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if lines.isEmpty {
                            Text("No output yet. mitmproxy messages appear here while the proxy runs.")
                                .foregroundStyle(theme.text3)
                                .padding(.vertical, 2)
                        }
                        ForEach(lines) { line in
                            row(line).id(line.id)
                        }
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: height)
                .background(theme.bgInset)
                .onAppear { scrollToEnd(reader) }
                .onChange(of: lines.last?.id) { scrollToEnd(reader) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Console Output")
    }

    private func row(_ line: ProxyConsoleLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: ProxyConsoleLog.timeText(line.time))
                .foregroundStyle(theme.text4)
                .frame(width: 72, alignment: .leading)
            Text(verbatim: line.text)
                .foregroundStyle(color(for: line.kind))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .lineSpacing(3)
        .padding(.vertical, 1.5)
    }

    private func color(for kind: ProxyConsoleLine.Kind) -> Color {
        switch kind {
        case .plain: return theme.text2
        case .good: return theme.ok
        case .warning: return theme.warn
        }
    }

    private func scrollToEnd(_ reader: ScrollViewProxy) {
        guard let last = lines.last?.id else { return }
        reader.scrollTo(last, anchor: .bottom)
    }
}

// MARK: - Setup steps

struct ProxySetupCard: View {
    struct Step: Identifiable {
        let number: Int
        let title: String
        /// Markdown. Text in backticks is shown as code.
        let text: String
        var id: Int { number }
    }

    let steps: [Step]
    let note: String

    @Environment(\.theme) private var theme

    var body: some View {
        ProxyPanel(title: "Setup Instructions", symbol: "book") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    stepRow(step)
                        .overlay(alignment: .bottom) {
                            if index < steps.count - 1 {
                                Rectangle().fill(theme.line).frame(height: 1)
                            }
                        }
                }
                warningNote
                    .padding(.top, 12)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 16)
        }
    }

    private func stepRow(_ step: Step) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: String(step.number))
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(theme.accentText)
                .frame(width: 24, height: 24)
                .background(theme.accent.opacity(0.10), in: Circle())
                .overlay(Circle().strokeBorder(theme.accent.opacity(0.30), lineWidth: 1))
                .frame(width: 28, alignment: .leading)
                .accessibilityLabel("Step \(step.number)")
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.text1)
                Text(styled(step.text))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.text2)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Turns the markdown into text, with code in a monospaced font on a darker background.
    private func styled(_ markdown: String) -> AttributedString {
        var text = (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
        for run in text.runs where run.inlinePresentationIntent?.contains(.code) == true {
            text[run.range].font = .system(size: 11.5, design: .monospaced)
            text[run.range].foregroundColor = theme.text1
            text[run.range].backgroundColor = theme.bgRaised2
        }
        return text
    }

    private var warningNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 12))
                .foregroundStyle(theme.warn)
            Text(note)
                .font(.system(size: 12))
                .foregroundStyle(theme.text1)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.warn.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.warn.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}
