//
//  PageComponents.swift
//  SnifLeaf-macOS
//
//  Building blocks for the full page screens (Benchmarks, AI Anomaly Detection):
//  a page container, cards with a title row, summary number cards and an empty state.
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
            .padding(.top, 24)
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
                .frame(minHeight: 44)
                .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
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
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.text3)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value)
                    .font(.system(size: 26, weight: .semibold))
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
        .background(theme.bgCard, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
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
        .frame(maxWidth: 340)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension PageEmptyState where Actions == EmptyView {
    init(symbol: String, title: String, message: String) {
        self.init(symbol: symbol, title: title, message: message, actions: { EmptyView() })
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
