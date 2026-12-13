// Licensed under GPL-3.0. See LICENSE.

import SwiftUI

/// The sidebar's colours on a space's own: see `SpaceChrome`, which works them out.
public struct SidebarPalette: Equatable, Sendable {
    /// A favorite's tile and the address bar.
    public let tile: Color
    public let tileHover: Color
    /// What a folder and the things in it sit on.
    public let ground: Color
    public let selection: Color
    /// The chosen favorite: further from its neighbours than a chosen row, as they sit side by side.
    public let chosenTile: Color
    /// Text, and the quieter level under it.
    public let ink: Color
    public let second: Color
    /// Dots, drop outlines and folder icons.
    public let mark: Color
    /// The darkest and lightest an icon can find itself on, as luminance.
    public let backdrop: ClosedRange<Double>

    public init(tile: Color, tileHover: Color, ground: Color, selection: Color, chosenTile: Color, ink: Color, second: Color, mark: Color, backdrop: ClosedRange<Double>) {
        self.tile = tile
        self.tileHover = tileHover
        self.ground = ground
        self.selection = selection
        self.chosenTile = chosenTile
        self.ink = ink
        self.second = second
        self.mark = mark
        self.backdrop = backdrop
    }

    /// Behind an icon that would melt into the sidebar.
    public var plate: Color { backdrop.upperBound < 0.4 ? .white : Color(white: 0.13) }
    /// A row under the pointer.
    public var hover: Color { tile }
    public var line: Color { ink.opacity(0.14) }
    /// A button that cannot be pressed: faint, but still to be seen on the colour.
    public var disabledOpacity: Double { 0.38 }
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
    /// Nil in private windows, the Agent space and anything opened beside the sidebar.
    @Entry public var nookSidebarPalette: SidebarPalette?
    /// In a private window: its space's colours are drawn darker.
    @Entry public var nookPrivateChrome = false
}
