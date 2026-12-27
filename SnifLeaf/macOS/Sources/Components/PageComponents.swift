//
//  PageComponents.swift
//  SnifLeaf-macOS
//
//  Building blocks for the full page screens (Benchmarks, AI Anomaly Detection,
//  Capture Status, App Capture, Agent Monitor): page container, cards, summary
//  number cards, empty/error states, and v4 token button and input styles.
//

import SwiftUI

/// Scrolls its content on the page background and keeps it at a readable width on big windows.
struct PageContainer<Content: View>: View {
    var maxWidth: CGFloat = 1240
    @ViewBuilder let content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                content()
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
        }
        .background(theme.bgPage)
    }
}

/// A rounded card on the page. The title row is optional and has room for things on the right.
struct PageCard<Trailing: View, Content: View>: View {
    let title: String?
    var count: Int? = nil
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.text1)
                        .lineLimit(1)
                    if let count {
                        Text(verbatim: String(count))
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(theme.text2)
                            .padding(.horizontal, 7)
                            .frame(height: 18)
                            .background(theme.bgRaised2, in: Capsule())
                    }
                    Spacer(minLength: 8)
                    trailing()
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 42)
                .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.isDark ? .clear : Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

extension PageCard where Trailing == EmptyView {
    init(title: String?, count: Int? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, count: count, trailing: { EmptyView() }, content: content)
    }
}

/// One number with a label above it and a short note under it.
struct StatCard: View {
    enum Tone { case normal, bad }

    let label: String
    let value: String
    /// Drawn smaller after the value, like "ms" or "%".
    var unit: String? = nil
    let note: String
    var tone: Tone = .normal

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.text3)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value)
                    .font(.system(size: 28, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(tone == .bad ? theme.danger : theme.text1)
                if let unit {
                    Text(verbatim: unit)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(tone == .bad ? theme.danger : theme.text3)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(note)
                .font(.system(size: 11))
                .foregroundStyle(theme.text3)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.isDark ? .clear : Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value)\(unit.map { " \($0)" } ?? ""), \(note)")
    }
}

/// A symbol in two soft circles, a title and a short message, centered in the space it gets.
/// The same look as the empty states in Live Logs.
struct PageEmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var actions: () -> Actions

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(theme.bgHover).frame(width: 72, height: 72)
                Circle().fill(theme.bgRaised2).frame(width: 54, height: 54)
                Image(systemName: symbol)
                    .font(.system(size: 22))
                    .foregroundStyle(theme.text2)
            }
            .accessibilityHidden(true)
            .padding(.bottom, 16)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.text1)
                .multilineTextAlignment(.center)
                .padding(.bottom, 6)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(theme.text2)
                .lineSpacing(4)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            actions()
                .padding(.top, 16)
        }
        .frame(maxWidth: 380)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension PageEmptyState where Actions == EmptyView {
    init(symbol: String, title: String, message: String) {
        self.init(symbol: symbol, title: title, message: message, actions: { EmptyView() })
    }
}

/// User-friendly error state with optional collapsible technical details so raw errors never clutter the card.
struct PageErrorState<Actions: View>: View {
    let title: String
    let message: String
    let technicalDetails: String?
    @ViewBuilder var actions: () -> Actions

    @Environment(\.theme) private var theme
    @State private var showDetails = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(theme.danger.opacity(0.10)).frame(width: 68, height: 68)
                Circle().fill(theme.danger.opacity(0.16)).frame(width: 50, height: 50)
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(theme.danger)
            }
            .accessibilityHidden(true)
            .padding(.bottom, 14)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.text1)
                .multilineTextAlignment(.center)
                .padding(.bottom, 6)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(theme.text2)
                .lineSpacing(4)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            actions()
                .padding(.top, 16)

            if let technicalDetails, !technicalDetails.isEmpty {
                DisclosureGroup(isExpanded: $showDetails) {
                    Text(technicalDetails)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.text3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.line, lineWidth: 1))
                        .padding(.top, 6)
                } label: {
                    Text("Technical details")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.text3)
                }
                .padding(.top, 14)
                .frame(maxWidth: 460)
            }
        }
        .frame(maxWidth: 460)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - v4 Token Button Styles

struct SnifLeafPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12, weight: .semibold))
            .foregroundStyle(theme.accentInk)
            .padding(.horizontal, compact ? 10 : 12)
            .frame(height: compact ? 24 : 28)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(backgroundColor(pressed: configuration.isPressed))
            )
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { isHovered = $0 }
    }

    private func backgroundColor(pressed: Bool) -> Color {
        if pressed { return theme.accent.opacity(0.85) }
        return isHovered ? theme.accentStrong : theme.accent
    }
}

struct SnifLeafSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12, weight: .medium))
            .foregroundStyle(theme.text1)
            .padding(.horizontal, compact ? 10 : 12)
            .frame(height: compact ? 24 : 28)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(configuration.isPressed ? theme.bgRaised2 : (isHovered ? theme.bgBtnHover : theme.bgRaised))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(theme.lineStrong, lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { isHovered = $0 }
    }
}

struct SnifLeafDangerButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12, weight: .medium))
            .foregroundStyle(theme.danger)
            .padding(.horizontal, compact ? 10 : 12)
            .frame(height: compact ? 24 : 28)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(theme.danger.opacity(configuration.isPressed ? 0.24 : (isHovered ? 0.18 : 0.12)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(theme.danger.opacity(0.32), lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { isHovered = $0 }
    }
}

extension View {
    /// Plain text field on the input surface, with a hairline border.
    /// Used instead of the system rounded border so fields match the rest of the app.
    func snifleafField(monospaced: Bool = false) -> some View {
        modifier(SnifLeafFieldModifier(monospaced: monospaced))
    }
}

private struct SnifLeafFieldModifier: ViewModifier {
    var monospaced: Bool
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 12, design: monospaced ? .monospaced : .default))
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(theme.bgInput, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.lineStrong, lineWidth: 1))
    }
}
