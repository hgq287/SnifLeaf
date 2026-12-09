//
//  Appearance.swift
//  SnifLeaf-macOS
//
//  The user's appearance choice (Dark, Light or System) and the High contrast switch.
//  Both are saved in UserDefaults, so they are kept across launches.
//

import SwiftUI
import AppKit

enum AppearanceMode: String, CaseIterable, Identifiable {
    case dark
    case light
    case system

    /// Used when nothing has been saved yet. The v3 design is dark first.
    static let defaultMode: AppearanceMode = .dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        case .system: return "System"
        }
    }

    var systemImage: String {
        switch self {
        case .dark: return "moon"
        case .light: return "sun.max"
        case .system: return "circle.lefthalf.filled"
        }
    }

    /// The scheme to force, or nil to follow the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    /// The AppKit appearance to force, or nil to follow the system.
    var nsAppearance: NSAppearance? {
        switch self {
        case .dark: return NSAppearance(named: .darkAqua)
        case .light: return NSAppearance(named: .aqua)
        case .system: return nil
        }
    }
}

/// UserDefaults keys for the appearance settings.
enum AppearanceStorageKey {
    static let mode = "appearance"
    static let highContrast = "appearanceHighContrast"
}

// MARK: - App root

/// Applies the saved appearance to everything below it and puts the resolved
/// `Theme` into the environment. Use it once, at the app root.
private struct AppThemeModifier: ViewModifier {
    @AppStorage(AppearanceStorageKey.mode) private var mode: AppearanceMode = .defaultMode
    @AppStorage(AppearanceStorageKey.highContrast) private var highContrast = false

    // With System, this is the scheme macOS is using.
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast

    func body(content: Content) -> some View {
        let theme = Theme(
            colorScheme: mode.colorScheme ?? systemColorScheme,
            // High contrast is on when the in-app switch is on,
            // or when macOS is set to Increase contrast.
            highContrast: highContrast || systemContrast == .increased
        )

        content
            .environment(\.theme, theme)
            .tint(theme.accent)
            .containerBackground(theme.bgWindow, for: .window)
            .preferredColorScheme(mode.colorScheme)
            .onAppear { applyAppKitAppearance(mode) }
            .onChange(of: mode) { _, newMode in applyAppKitAppearance(newMode) }
    }

    /// preferredColorScheme(nil) does not always switch a window back to the
    /// system look on macOS, so the app appearance is set as well.
    private func applyAppKitAppearance(_ mode: AppearanceMode) {
        NSApp.appearance = mode.nsAppearance
    }
}

extension View {
    /// Applies the saved appearance and provides `\.theme`. Use once, at the app root.
    func appTheme() -> some View {
        modifier(AppThemeModifier())
    }
}

// MARK: - Title bar menu

/// The Appearance button in the window toolbar. It shows a moon when the
/// window is dark and a sun when it is light.
struct AppearanceMenu: View {
    @AppStorage(AppearanceStorageKey.mode) private var mode: AppearanceMode = .defaultMode
    @AppStorage(AppearanceStorageKey.highContrast) private var highContrast = false
    @Environment(\.theme) private var theme

    var body: some View {
        Menu {
            Section("Appearance") {
                Picker("Appearance", selection: $mode) {
                    ForEach(AppearanceMode.allCases) { option in
                        Label(option.title, systemImage: option.systemImage)
                            .tag(option)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Divider()

            Toggle(isOn: $highContrast) {
                Label("High contrast", systemImage: "circle.righthalf.filled")
            }
        } label: {
            Label("Appearance", systemImage: theme.isDark ? "moon" : "sun.max")
        }
        .menuIndicator(.hidden)
        .help("Appearance: \(mode.title)")
        .accessibilityLabel("Appearance: \(mode.title)")
    }
}
