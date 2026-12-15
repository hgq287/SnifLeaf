//
//  LogListEmptyStateView.swift
//  SnifLeaf-macOS
//
//  What the Live Logs table shows when it has no rows: either nothing has been
//  captured yet, or the search and host filter match nothing.
//

import SwiftUI

struct LogListEmptyStateView: View {
    enum Kind {
        /// The database has no logs at all.
        case noLogs
        /// There are logs, but none match the search text or the host filter.
        case noMatches
    }

    let kind: Kind
    /// Clears the search text and the host filter. Used by the no matches state.
    let onClearFilters: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            glyph
                .padding(.bottom, 16)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.text1)
                .padding(.bottom, 6)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(theme.text2)
                .lineSpacing(4)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if kind == .noMatches {
                Button("Clear Search and Filters", action: onClearFilters)
                    .controlSize(.regular)
                    .padding(.top, 16)
            }
        }
        .frame(maxWidth: 340)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bgContent)
    }

    private var title: String {
        switch kind {
        case .noLogs: return "No Logs Captured"
        case .noMatches: return "No Matching Logs"
        }
    }

    private var message: String {
        switch kind {
        case .noLogs:
            return "Start the proxy to begin capturing network traffic. Requests show up here as soon as an app sends traffic through \(ProxyAddress.display)."
        case .noMatches:
            return "No logs match your search or filters."
        }
    }

    private var symbolName: String {
        switch kind {
        case .noLogs: return "network.slash"
        case .noMatches: return "magnifyingglass"
        }
    }

    // Two soft circles behind the symbol, like the design.
    private var glyph: some View {
        ZStack {
            Circle()
                .fill(theme.bgHover)
                .frame(width: 72, height: 72)
            Circle()
                .fill(theme.bgRaised2)
                .frame(width: 54, height: 54)
            Image(systemName: symbolName)
                .font(.system(size: 22))
                .foregroundStyle(theme.text2)
        }
        .accessibilityHidden(true)
    }
}
