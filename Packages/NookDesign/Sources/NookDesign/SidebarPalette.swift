// Licensed under GPL-3.0. See LICENSE.

import SwiftUI

/// The sidebar's colours, drawn from the space's own: white on its colour in light, tints of it in dark.
public struct SidebarPalette: Equatable, Sendable {
    /// The space's colour, deep enough for white text.
    public let accent: Color
    public let dark: Bool

    public init(accent: Color, dark: Bool) {
        self.accent = accent
        self.dark = dark
    }

    /// The address bar and favorite tiles.
    public var field: Color { dark ? .white.opacity(0.07) : .black.opacity(0.18) }
    public var fieldHover: Color { dark ? .white.opacity(0.12) : .black.opacity(0.26) }
    /// What a folder and the things in it sit on.
    public var ground: Color { .black.opacity(dark ? 0.28 : 0.22) }
    /// A row under the pointer.
    public var hover: Color { dark ? .white.opacity(0.07) : .black.opacity(0.14) }
    public var selection: Color { dark ? accent.mix(with: .white, by: 0.07).opacity(0.67) : accent.mix(with: .black, by: 0.54) }
    public var line: Color { .white.opacity(dark ? 0.12 : 0.35) }
    /// Text, and the quieter two levels under it.
    public var ink: Color { .white.opacity(dark ? 0.94 : 1) }
    public var second: Color { .white.opacity(dark ? 0.66 : 0.95) }
    public var third: Color { .white.opacity(dark ? 0.44 : 0.88) }
    /// Dots, drop outlines and folder icons: the colour itself would vanish into a light ground.
    /// A button that cannot be pressed: faint, but still to be seen on the colour.
    public var disabledOpacity: Double { dark ? 0.3 : 0.45 }
    public var mark: Color { dark ? accent.mix(with: .white, by: 0.45) : .white }
}

extension View {
    /// FORK: the three levels words take on a colour. Text ignores a plain colour's second and third and draws its
    /// own fainter ones (about 57% and 32% of white); a one-colour gradient is kept as set.
    public func nookForeground(_ primary: Color, _ second: Color, _ third: Color) -> some View {
        let flat = { (colour: Color) in LinearGradient(colors: [colour, colour], startPoint: .top, endPoint: .bottom) }
        return foregroundStyle(flat(primary), flat(second), flat(third))
    }
}

extension EnvironmentValues {
    /// Nil in private windows, the Agent space, Liquid Glass and anything opened beside the sidebar.
    @Entry public var nookSidebarPalette: SidebarPalette?
}
