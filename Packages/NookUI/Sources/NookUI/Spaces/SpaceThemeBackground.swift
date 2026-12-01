// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceThemeBackground.swift
//  NookUI
//
//  The window and sidebar fill for a space: its theme when it has one, else the accent gradient.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookTabsCore
import NookSettings

public struct SpaceChromeBackground: View {
    let theme: SpaceTheme?
    let accent: Color
    let isActive: Bool
    /// Off for small previews: each live behind-window blur is a WindowServer layer of its own.
    var blursBehind = true
    /// A space's own sidebar ground. Off for private windows, the Agent space and small previews.
    var vivid = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.nookSettings) private var settings

    public init(theme: SpaceTheme?, accent: Color, isActive: Bool, blursBehind: Bool = true, vivid: Bool = false) {
        self.theme = theme
        self.accent = accent
        self.isActive = isActive
        self.blursBehind = blursBehind
        self.vivid = vivid
    }

    private var translucent: Bool { blursBehind && settings.themeTranslucency && !reduceTransparency }

    /// Liquid Glass, off with Reduce Transparency and in small previews.
    private var glass: Bool { blursBehind && settings.chromeGlass && !reduceTransparency }

    public var body: some View {
        if glass {
            glassBody
        } else if let theme {
            let resolved = theme.resolve(systemDark: colorScheme == .dark, dimmed: !isActive)
            let twoTone = theme.points.count > 1
            LinearGradient(
                colors: vivid ? vividStops(theme.points.map { SpaceTheme.puckColor($0, dark: false) }, dark: resolved.isDark,
                                           // A space's intensity leans the chosen strength; 0.6, the default, leaves it.
                                           lean: 0.7 + 0.5 * theme.intensity)
                    : resolved.stops.map(Color.init),
                startPoint: twoTone ? .topLeading : .top,
                endPoint: twoTone ? .bottomTrailing : .bottom)
                // Intensity is how much of the desktop shows through, as in Arc.
                // White text needs most of the light ground kept.
                .opacity(!translucent ? 1 : max(vivid && !resolved.isDark ? 0.9 : 0,
                                               NookDesign.Surface.themeTintOpacity(intensity: theme.intensity)))
                .background {
                    #if os(macOS)
                    if translucent { BehindWindowBlur(isDark: resolved.isDark) }
                    #endif
                }
                .overlay {
                    // Only when there is grain: an overlay blend is its own compositing pass every
                    // frame the window redraws, invisible or not.
                    if resolved.grain > 0.001 {
                        FilmGrain(opacity: resolved.grain * NookDesign.Surface.themeGrainOpacity, overlay: resolved.overlay, blend: .normal)
                    }
                }
        } else if vivid, let rgb = ThemeRGB(accent) {
            LinearGradient(colors: vividStops([rgb], dark: colorScheme == .dark), startPoint: .top, endPoint: .bottom)
        } else {
            NookDesign.Surface.containerGradient(accent: accent, isActive: isActive)
        }
    }

    /// One colour shades from top to bottom; several give a stop each. An inactive window fades a little.
    private func vividStops(_ colours: [ThemeRGB], dark: Bool, lean: Double = 1) -> [Color] {
        let chosen = (dark ? settings.sidebarStrengthDark : settings.sidebarStrengthLight) * lean
        let strength = min(1, max(dark ? 0 : 0.4, chosen) - (isActive ? 0 : 0.2))
        let grounds = colours.map { SidebarTone.ground($0, dark: dark, strength: strength) }
        if grounds.count == 1 { return [Color(grounds[0].top), Color(grounds[0].bottom)] }
        return grounds.map { Color($0.top) }
    }

    /// The desktop, blurred, under a veil as thick as the frost chosen, tinted with the space's colours.
    private var glassBody: some View {
        let resolved = theme?.resolve(systemDark: colorScheme == .dark, dimmed: !isActive)
        let colors = resolved?.stops.map(Color.init) ?? [accent, accent.opacity(0.6)]
        let isDark = resolved?.isDark ?? (colorScheme == .dark)
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            .opacity(0.08 + 0.62 * settings.glassColour)
            .background {
                #if os(macOS)
                ZStack {
                    BehindWindowBlur(isDark: isDark)
                    (isDark ? Color.black : Color.white).opacity(0.05 + 0.55 * settings.glassFrost)
                }
                #endif
            }
    }
}

#if os(macOS)
/// The desktop, blurred, behind a themed space's chrome. WindowServer does the blur, and only
/// themed spaces pay for it; a space without a theme keeps the flat gradient.
private struct BehindWindowBlur: NSViewRepresentable {
    let isDark: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        // Inactive windows go flat gray, which is the dimming the chrome wants anyway.
        view.state = .followsWindowActiveState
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

private extension ThemeRGB {
    init?(_ color: Color) {
        #if os(macOS)
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
        #else
        return nil
        #endif
    }
}

extension SpaceRecord {
    /// The colour the space's sidebar is painted from: its theme's first colour, else its accent.
    public var chromeColour: Color {
        theme?.points.first.map { Color(SpaceTheme.puckColor($0, dark: false)) } ?? accentColor
    }

    /// The top of the sidebar as a window paints it (`SpaceChromeBackground`), which what floats over that
    /// window matches.
    public func sidebarGround(dark: Bool, strength: Double) -> Color? {
        let lean = theme.map { 0.7 + 0.5 * $0.intensity } ?? 1
        let strength = min(1, max(dark ? 0 : 0.4, strength * lean))
        return ThemeRGB(chromeColour).map { Color(SidebarTone.ground($0, dark: dark, strength: strength).top) }
    }
}

extension SidebarPalette {
    /// The sidebar's colours for a space's colour, deepened as far as its white words need.
    init(spaceColour: Color, dark: Bool) {
        self.init(accent: ThemeRGB(spaceColour).map { Color(SidebarTone.base($0)) } ?? spaceColour, dark: dark)
    }
}

/// Hands what it wraps the space's sidebar colours and text tints, in the appearance it is shown in.
private struct SidebarPaletteScope: ViewModifier {
    /// Nil where there are none: a private window, the Agent space.
    let accent: Color?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.nookSettings) private var settings

    func body(content: Content) -> some View {
        // Liquid Glass lets the desktop through, so the system's own text colours stay.
        if let accent, !settings.chromeGlass {
            let palette = SidebarPalette(spaceColour: accent, dark: colorScheme == .dark)
            content
                .environment(\.nookSidebarPalette, palette)
                .nookForeground(palette.ink, palette.second, palette.third)
        } else {
            content
        }
    }
}

extension View {
    /// The sidebar colours of `space`: its theme's first colour at full strength, else its accent.
    public func sidebarPalette(for space: SpaceRecord?) -> some View {
        let accent = space.flatMap { space -> Color? in
            guard !space.isAgent else { return nil }
            return space.chromeColour
        }
        return modifier(SidebarPaletteScope(accent: accent))
    }

    /// Forces the theme's light or dark appearance on the chrome it wraps. Pages are not
    /// wrapped: a site keeps following the system, as in Arc.
    public func spaceThemeAppearance(_ theme: SpaceTheme?) -> some View {
        transformEnvironment(\.colorScheme) { scheme in
            switch theme?.mode {
            case .light?: scheme = .light
            case .dark?: scheme = .dark
            case .auto?, nil: break
            }
        }
    }
}
