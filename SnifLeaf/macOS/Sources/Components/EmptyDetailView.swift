//
//  EmptyDetailView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 27/6/25.
//
//  What the inspector shows when no row is selected.
//

import SwiftUI

struct EmptyDetailView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(theme.bgHover).frame(width: 72, height: 72)
                Circle().fill(theme.bgRaised2).frame(width: 54, height: 54)
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 22))
                    .foregroundStyle(theme.text2)
            }
            .accessibilityHidden(true)
            .padding(.bottom, 16)

            Text("No Log Selected")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.text1)
                .padding(.bottom, 6)

            // The text wraps by lines and never by letters, and grows in height instead of
            // overlapping the title. This was the bug in narrow inspectors.
            Text("Select a request in the list to see its summary, headers and body.")
                .font(.system(size: 12))
                .foregroundStyle(theme.text2)
                .lineSpacing(4)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { moveHint; searchHint }
                VStack(spacing: 6) { moveHint; searchHint }
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: 300)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bgWindow)
    }

    private var moveHint: some View {
        hint(keys: ["\u{2191}", "\u{2193}"], label: "Move")
    }

    private var searchHint: some View {
        hint(keys: ["\u{2318}F"], label: "Search")
    }

    private func hint(keys: [String], label: String) -> some View {
        HStack(spacing: 5) {
            ForEach(keys, id: \.self) { KeyCap(text: $0) }
            Text(label)
        }
        .font(.system(size: 11))
        .foregroundStyle(theme.text3)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// A key drawn like a keyboard key, for shortcut hints.
private struct KeyCap: View {
    let text: String

    @Environment(\.theme) private var theme

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(theme.text2)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 16)
            .background(theme.bgRaised2, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(theme.lineStrong, lineWidth: 1))
    }
}

#Preview {
    EmptyDetailView()
        .frame(width: 300, height: 500)
}
