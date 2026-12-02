// Licensed under GPL-3.0. See LICENSE.

import SwiftUI

/// The sidebar's colours, drawn from the space's own: white on its colour in light, tints of it in dark.
public struct SidebarPalette: Equatable, Sendable {
    /// The space's colour; everything here is a tone of it.
    public let accent: Color
    public let dark: Bool

    public init(accent: Color, dark: Bool) {
        self.accent = accent
        self.dark = dark
    }

    /// The address bar.
    public var field: Color { accent.tone(.surface, dark ? 31 : 100) }
    public var fieldHover: Color { accent.tone(.surface, dark ? 36 : 92) }
    /// A favorite's tile.
    public var tile: Color { accent.tone(.surface, dark ? 24 : 98) }
    public var tileHover: Color { accent.tone(.surface, dark ? 31 : 92) }
    /// What a folder and the things in it sit on.
    public var ground: Color { accent.tone(.surface, dark ? 11 : 90) }
    /// A row under the pointer.
    public var hover: Color { base.opacity(0.08) }
    public var selection: Color { accent.tone(.selection, dark ? 38 : 84) }
    public var line: Color { base.opacity(0.10) }
    private var base: Color { dark ? .white : .black }
    /// Text, and the quieter two levels under it.
    public var ink: Color { accent.tone(.ink, dark ? 98 : 8) }
    public var second: Color { ink.opacity(dark ? 0.66 : 0.72) }
    public var third: Color { ink.opacity(dark ? 0.5 : 0.6) }
    /// A button that cannot be pressed: faint, but still to be seen on the colour.
    public var disabledOpacity: Double { 0.38 }
    /// Dots, drop outlines and folder icons, light or dark enough to be seen on the ground.
    public var mark: Color { accent.tone(.accent, dark ? 75 : 40) }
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
