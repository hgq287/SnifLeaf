//
//  Theme.swift
//  SnifLeaf-macOS
//
//  Color tokens from the v3 prototype (docs/TOKENS.md and styles/tokens.css).
//  Each token has a dark and a light value. Some tokens also have a high contrast
//  value, used when the user turns on High contrast in the app or in System Settings.
//
//  The colors are resolved in Swift, not in the asset catalog, because asset colors
//  cannot follow the in-app High contrast switch. Read the current theme with
//  `@Environment(\.theme) private var theme`.
//

import SwiftUI

struct Theme {
    /// The color scheme these colors were resolved for.
    let colorScheme: ColorScheme
    /// True when high contrast values are in use.
    let isHighContrast: Bool

    var isDark: Bool { colorScheme == .dark }

    /// `--bg-desktop`
    let bgDesktop: Color

    /// `--bg-window`
    let bgWindow: Color

    /// `--bg-sidebar`
    let bgSidebar: Color

    /// `--bg-content`
    let bgContent: Color

    /// `--bg-raised`
    let bgRaised: Color

    /// `--bg-raised-2`
    let bgRaised2: Color

    /// `--bg-hover`
    let bgHover: Color

    /// `--bg-row-alt`
    let bgRowAlt: Color

    /// `--bg-selected`
    let bgSelected: Color

    /// `--bg-selected-strong`
    let bgSelectedStrong: Color

    /// `--bg-input`
    let bgInput: Color

    /// `--line`
    let line: Color

    /// `--line-strong`
    let lineStrong: Color

    /// `--line-focus`
    let lineFocus: Color

    /// `--text-1`
    let text1: Color

    /// `--text-2`
    let text2: Color

    /// `--text-3`
    let text3: Color

    /// `--text-4`
    let text4: Color

    /// `--accent`
    let accent: Color

    /// `--accent-strong`
    let accentStrong: Color

    /// `--accent-ink`
    let accentInk: Color

    /// `--ok`
    let ok: Color

    /// `--info`
    let info: Color

    /// `--warn`
    let warn: Color

    /// `--danger`
    let danger: Color

    /// `--server`
    let server: Color

    /// `--m-get`
    let mGet: Color

    /// `--m-post`
    let mPost: Color

    /// `--m-put`
    let mPut: Color

    /// `--m-patch`
    let mPatch: Color

    /// `--m-delete`
    let mDelete: Color

    /// `--m-other`
    let mOther: Color

    /// `--lat-ok`
    let latOk: Color

    /// `--lat-slow`
    let latSlow: Color

    /// `--lat-very-slow`
    let latVerySlow: Color

    /// `--error-text`
    let errorText: Color

    /// `--bg-page`
    let bgPage: Color

    /// `--bg-card`
    let bgCard: Color

    /// `--bg-inset`
    let bgInset: Color

    /// `--bg-seg`
    let bgSeg: Color

    /// `--bg-seg-on`
    let bgSegOn: Color

    /// `--bg-btn-hover`
    let bgBtnHover: Color

    /// `--hair`
    let hair: Color

    /// `--track`
    let track: Color

    /// `--nav-active`
    let navActive: Color

    /// `--scroll-thumb`
    let scrollThumb: Color

    /// `--scroll-thumb-hover`
    let scrollThumbHover: Color

    /// `--statusbar-bg`
    let statusbarBg: Color

    /// `--bg-pop`
    let bgPop: Color

    /// `--accent-text`
    let accentText: Color

    /// `--danger-ink`
    let dangerInk: Color

    /// `--lat-ok-text`
    let latOkText: Color

    /// `--lat-slow-text`
    let latSlowText: Color

    /// `--lat-very-slow-text`
    let latVerySlowText: Color

    /// `--code-k`
    let codeK: Color

    /// `--code-s`
    let codeS: Color

    /// `--code-n`
    let codeN: Color

    /// `--code-b`
    let codeB: Color

    /// `--tag-ink`
    let tagInk: Color

    /// `--info-ink`
    let infoInk: Color

    /// Background behind search matches in table cells. The `mark` style in components.css:
    /// the warn color at 28 percent, stronger in high contrast.
    let searchHighlight: Color

    init(colorScheme: ColorScheme, highContrast: Bool) {
        self.colorScheme = colorScheme
        self.isHighContrast = highContrast

        let dark = colorScheme == .dark
        let hc = highContrast
        func pick(_ darkValue: Swatch, _ lightValue: Swatch) -> Color {
            (dark ? darkValue : lightValue).color
        }

        bgDesktop = pick(.hex(0x0b0c0e), .hex(0xd9dadd))
        bgWindow = pick(.hex(0x141518), .hex(0xf4f4f6))
        bgSidebar = pick(.hex(0x17181c), .hex(0xebecef))
        bgContent = pick(.hex(0x111215), .hex(0xffffff))
        bgRaised = pick(.hex(0x1a1c20), .hex(0xf6f6f8))
        bgRaised2 = pick(.hex(0x212328), .hex(0xffffff))
        bgHover = pick(.rgb(255, 255, 255, 0.035), .rgb(0, 0, 0, 0.045))
        bgRowAlt = pick(.rgb(255, 255, 255, 0.012), .rgb(0, 0, 0, 0.022))
        bgSelected = pick(hc ? .rgb(84, 200, 145, 0.3) : .rgb(84, 200, 145, 0.14), hc ? .rgb(26, 149, 96, 0.28) : .rgb(26, 149, 96, 0.15))
        bgSelectedStrong = pick(hc ? .rgb(84, 200, 145, 0.42) : .rgb(84, 200, 145, 0.22), hc ? .rgb(26, 149, 96, 0.4) : .rgb(26, 149, 96, 0.26))
        bgInput = pick(.hex(0x0d0e10), .hex(0xffffff))
        line = pick(hc ? .rgb(255, 255, 255, 0.22) : .rgb(255, 255, 255, 0.07), hc ? .rgb(0, 0, 0, 0.3) : .rgb(0, 0, 0, 0.09))
        lineStrong = pick(hc ? .rgb(255, 255, 255, 0.4) : .rgb(255, 255, 255, 0.11), hc ? .rgb(0, 0, 0, 0.55) : .rgb(0, 0, 0, 0.16))
        lineFocus = pick(.rgb(84, 200, 145, 0.55), .rgb(26, 149, 96, 0.65))
        text1 = pick(.hex(0xeceef1), .hex(0x1b1c1f))
        text2 = pick(hc ? .hex(0xd3d6dc) : .hex(0xa6abb4), hc ? .hex(0x2c2e33) : .hex(0x4b4e55))
        text3 = pick(hc ? .hex(0xb0b5bd) : .hex(0x7d838e), hc ? .hex(0x3f4248) : .hex(0x62666e))
        text4 = pick(hc ? .hex(0x8a8f98) : .hex(0x4b5059), hc ? .hex(0x6b6f77) : .hex(0xa3a6ad))
        accent = pick(.hex(0x54c891), .hex(0x1f9d63))
        accentStrong = pick(.hex(0x6ee0a8), .hex(0x26b575))
        accentInk = pick(.hex(0x07130d), .hex(0xffffff))
        ok = pick(.hex(0x4fc58a), .hex(0x167f49))
        info = pick(.hex(0x5aa9ff), .hex(0x1d68c9))
        warn = pick(.hex(0xe8b04b), hc ? .hex(0x7d4500) : .hex(0xa65f00))
        danger = pick(.hex(0xf06a6a), .hex(0xd02f2c))
        server = pick(.hex(0xc58af9), .hex(0x8a3fd0))
        mGet = pick(.hex(0x6fb3ff), .hex(0x1c63c0))
        mPost = pick(.hex(0x5fd39b), .hex(0x17794a))
        mPut = pick(.hex(0xe9b35a), hc ? .hex(0x7d4500) : .hex(0xa05a05))
        mPatch = pick(.hex(0xe0a0ff), .hex(0x8e3ec0))
        mDelete = pick(.hex(0xf27c7c), .hex(0xc42d2d))
        mOther = pick(.hex(0x9aa1ab), .hex(0x656a73))
        latOk = pick(.hex(0x4fc58a), .hex(0x2fb06f))
        latSlow = pick(.hex(0xe8b04b), .hex(0xe0a21f))
        latVerySlow = pick(.hex(0xf06a6a), .hex(0xe0504d))
        errorText = pick(.hex(0xf1a7a7), .hex(0xb42323))
        bgPage = pick(.hex(0x111215), .hex(0xf4f4f6))
        bgCard = pick(.hex(0x1a1c20), .hex(0xffffff))
        bgInset = pick(.hex(0x0d0e10), .hex(0xf1f1f4))
        bgSeg = pick(.hex(0x0d0e10), .rgb(0, 0, 0, 0.07))
        bgSegOn = pick(.hex(0x26282e), .hex(0xffffff))
        bgBtnHover = pick(.hex(0x2a2c32), .hex(0xf0f0f3))
        hair = pick(hc ? .rgb(255, 255, 255, 0.1) : .rgb(255, 255, 255, 0.022), hc ? .rgb(0, 0, 0, 0.14) : .rgb(0, 0, 0, 0.055))
        track = pick(.rgb(255, 255, 255, 0.06), .rgb(0, 0, 0, 0.08))
        navActive = pick(.rgb(255, 255, 255, 0.075), .rgb(0, 0, 0, 0.085))
        scrollThumb = pick(.rgb(255, 255, 255, 0.09), .rgb(0, 0, 0, 0.2))
        scrollThumbHover = pick(.rgb(255, 255, 255, 0.16), .rgb(0, 0, 0, 0.34))
        statusbarBg = pick(.hex(0x16171a), .hex(0xececef))
        bgPop = pick(.rgb(30, 32, 37, 0.97), .rgb(255, 255, 255, 0.98))
        accentText = pick(.hex(0x54c891), .hex(0x0f7a49))
        dangerInk = pick(.hex(0x1c0606), .hex(0xffffff))
        latOkText = pick(.hex(0x4fc58a), .hex(0x167a47))
        latSlowText = pick(.hex(0xe8b04b), hc ? .hex(0x7d4500) : .hex(0x9a5b00))
        latVerySlowText = pick(.hex(0xf06a6a), .hex(0xc42d2d))
        codeK = pick(.hex(0x8cc8ff), .hex(0x0b5cad))
        codeS = pick(.hex(0x9ad9a8), .hex(0x1a7f37))
        codeN = pick(.hex(0xf0b37a), .hex(0xa65200))
        codeB = pick(.hex(0xd99cf5), .hex(0x8250df))
        tagInk = pick(.hex(0x1b1404), .hex(0x1b1404))
        infoInk = pick(.hex(0x04121f), .hex(0xffffff))
        searchHighlight = pick(hc ? .rgb(232, 176, 75, 0.45) : .rgb(232, 176, 75, 0.28), hc ? .rgb(125, 69, 0, 0.32) : .rgb(166, 95, 0, 0.28))
    }

    /// The default theme: dark, normal contrast. Matches the v3 prototype.
    static let standard = Theme(colorScheme: .dark, highContrast: false)
}

/// One token value, written the same way as in the CSS file.
private enum Swatch {
    case hex(UInt32)
    case rgb(UInt8, UInt8, UInt8, Double)

    var color: Color {
        switch self {
        case .hex(let value):
            return Color(
                .sRGB,
                red: Double((value >> 16) & 0xFF) / 255,
                green: Double((value >> 8) & 0xFF) / 255,
                blue: Double(value & 0xFF) / 255,
                opacity: 1
            )
        case .rgb(let red, let green, let blue, let alpha):
            return Color(
                .sRGB,
                red: Double(red) / 255,
                green: Double(green) / 255,
                blue: Double(blue) / 255,
                opacity: alpha
            )
        }
    }
}

// MARK: - Environment

extension EnvironmentValues {
    /// The resolved theme for the current appearance and contrast.
    /// It is set once at the app root by `appTheme()`.
    @Entry var theme: Theme = .standard
}
