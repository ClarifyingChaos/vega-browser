// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceThemeBackground.swift
//  NookUI
//
//  The window and sidebar fill for a space: its theme's gradient over the blurred desktop, as in Arc. Private windows and the
//  Agent space have no theme, and keep the accent gradient.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookTabsCore

public struct SpaceChromeBackground: View {
    let theme: SpaceTheme?
    let accent: Color
    let isActive: Bool
    /// Off for small previews and floating panels: each live behind-window blur is a WindowServer layer of its own.
    var blursBehind = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.nookPrivateChrome) private var darker

    public init(theme: SpaceTheme?, accent: Color, isActive: Bool, blursBehind: Bool = true) {
        self.theme = theme
        self.accent = accent
        self.isActive = isActive
        self.blursBehind = blursBehind
    }

    public var body: some View {
        if let theme {
            let chrome = SpaceChrome(theme, dark: colorScheme == .dark, darker: darker)
            let away: Color = chrome.dark ? .black : .white
            ZStack {
                #if os(macOS)
                // Without the desktop the colour still sits on something, so Intensity always does the same.
                if blursBehind && !reduceTransparency { BehindWindowBlur(isDark: chrome.dark) }
                else { Color(SpaceChrome.base(dark: chrome.dark)) }
                #else
                Color(SpaceChrome.base(dark: chrome.dark))
                #endif
                away.opacity(chrome.veil)
                SpaceGradientFill(style: theme.style, stops: chrome.stops.map(Color.init)).opacity(chrome.opacity)
                if chrome.scrim > 0 { away.opacity(chrome.scrim) }
            }
        } else {
            NookDesign.Surface.containerGradient(accent: accent, isActive: isActive)
        }
    }
}

/// A theme's colours laid out in its style.
struct SpaceGradientFill: View {
    let style: SpaceTheme.Style
    let stops: [Color]

    var body: some View {
        let gradient = Gradient(colors: stops).colorSpace(.perceptual)
        switch stops.count < 2 ? .plain : style {
        case .plain: stops[0]
        case .fade: Rectangle().fill(.linearGradient(gradient, startPoint: .top, endPoint: .bottom))
        case .diagonal: Rectangle().fill(.linearGradient(gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
        case .glow: Rectangle().fill(.ellipticalGradient(gradient, center: .topLeading, startRadiusFraction: 0, endRadiusFraction: 0.6))
        case .mesh:
            ZStack {
                stops[0]
                blob(stops[1], at: .topTrailing)
                blob(stops[1], at: .bottomLeading)
            }
        }
    }

    private func blob(_ colour: Color, at corner: UnitPoint) -> some View {
        EllipticalGradient(colors: [colour, colour.opacity(0)], center: corner, startRadiusFraction: 0, endRadiusFraction: 0.85)
    }
}

#if os(macOS)
/// The desktop, blurred, behind a space's chrome. WindowServer does the blur.
private struct BehindWindowBlur: NSViewRepresentable {
    let isDark: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        // The same in front or behind: what can be read on it was worked out for this one.
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        // A theme's forced light or dark mode has to reach the material too.
        view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}
#endif

extension Color {
    init(_ rgb: ThemeRGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}

extension SpaceRecord {
    /// The colour the space's sidebar is painted from: its theme's first colour, else its accent.
    public var chromeColour: Color {
        theme?.points.first.map { Color(SpaceTheme.puckColor($0, dark: false)) } ?? accentColor
    }

    /// The theme its chrome is drawn from: its own, else one of its accent. None for the Agent space.
    public var chromeTheme: SpaceTheme? { isAgent ? nil : theme ?? SpaceTheme(accentHex: accentHex) }
}

extension SidebarPalette {
    init(_ chrome: SpaceChrome) {
        func tint(_ tint: SpaceChrome.Tint, plus: Double = 0, times: Double = 1) -> Color { (tint.white ? Color.white : .black).opacity(min(0.6, tint.opacity * times + plus)) }
        let (tile, chosen) = (chrome.tile, chrome.selection)
        // Between the tile and the chosen one where they go the same way, so words read on it too.
        self.init(tile: tint(tile), tileHover: tint(tile, plus: tile.white == chosen.white ? max(0, chosen.opacity - tile.opacity) / 2 : 0),
                  ground: tint(chrome.well), selection: tint(chosen), chosenTile: tint(chosen, times: 1.7), ink: Color(chrome.ink),
                  second: Color(chrome.ink).opacity(chrome.inkSecondary), mark: Color(chrome.mark), backdrop: chrome.backdrop)
    }
}

/// Hands what it wraps the space's sidebar colours and text tints, in the appearance it is shown in.
private struct SidebarPaletteScope: ViewModifier {
    /// Nil where there are none: the Agent space.
    let theme: SpaceTheme?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.nookPrivateChrome) private var darker

    func body(content: Content) -> some View {
        if let theme {
            let palette = SidebarPalette(SpaceChrome(theme, dark: colorScheme == .dark, darker: darker))
            content
                .environment(\.nookSidebarPalette, palette)
                .nookForeground(palette.ink, palette.second, palette.second)
        } else {
            content
        }
    }
}

extension View {
    /// The sidebar colours of `space`, or of the theme being made for a new one.
    public func sidebarPalette(for space: SpaceRecord?, draft: SpaceTheme? = nil) -> some View {
        modifier(SidebarPaletteScope(theme: draft ?? space?.chromeTheme))
    }
}
