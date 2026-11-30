// Licensed under GPL-3.0. See LICENSE.

import SwiftUI

/// The sidebar's colours, drawn from the space's own: "Richer colour", or "White cards", in either appearance.
public struct SidebarPalette: Equatable, Sendable {
    public let accent: Color
    public let cards: Bool
    public let dark: Bool

    public init(accent: Color, cards: Bool, dark: Bool) {
        self.accent = accent
        self.cards = cards
        self.dark = dark
    }

    /// The address bar, favorite tiles and folders.
    public var field: Color { cards ? .white.opacity(dark ? 0.1 : 0.55) : accent.opacity(dark ? 0.3 : 0.38) }
    public var fieldHover: Color { cards ? .white.opacity(dark ? 0.16 : 0.8) : accent.opacity(dark ? 0.42 : 0.48) }
    /// A row under the pointer.
    public var hover: Color { cards ? .white.opacity(dark ? 0.08 : 0.6) : accent.opacity(dark ? 0.2 : 0.16) }
    public var selection: Color {
        if dark { return cards ? accent.mix(with: .white, by: 0.25).opacity(0.55) : .white.opacity(0.18) }
        return cards ? accent.mix(with: .white, by: 0.76) : .white.opacity(0.95)
    }
    public var line: Color { cards ? (dark ? .white.opacity(0.16) : accent.opacity(0.24)) : accent.opacity(dark ? 0.55 : 0.34) }
    /// Text, and the quieter two levels under it.
    public var ink: Color { dark ? .white.opacity(0.94) : cards ? .black.opacity(0.85) : accent.mix(with: .black, by: 0.7) }
    public var second: Color {
        if dark { return cards ? .white.opacity(0.66) : accent.mix(with: .white, by: 0.75).opacity(0.85) }
        return cards ? .black.opacity(0.58) : accent.mix(with: .black, by: 0.62).opacity(0.9)
    }
    public var third: Color {
        if dark { return cards ? .white.opacity(0.46) : accent.mix(with: .white, by: 0.7).opacity(0.62) }
        return cards ? .black.opacity(0.4) : accent.mix(with: .black, by: 0.62).opacity(0.8)
    }
}

extension EnvironmentValues {
    /// Nil in private windows, the Agent space and anything opened beside the sidebar.
    @Entry public var nookSidebarPalette: SidebarPalette?
}
