// Licensed under GPL-3.0. See LICENSE.
//
//  VegaTheme.swift
//  NookDesign
//
//  The colour all of Vega is drawn in: that of the space in front. Windows, panels, dialogs and controls
//  take their shades from it, so nothing of Vega's carries a colour of its own.
//

import Observation
import SwiftUI

@Observable
public final class VegaTheme {
    /// Written on the main thread, as the window in front changes space.
    nonisolated(unsafe) public static let shared = VegaTheme()
    /// Vega's teal until a window says otherwise.
    public var accent = Color(hex: "#528B9D")
}

public extension Color {
    /// This colour, darkened until white text reads on it (relative luminance at most `limit`).
    func deepened(to limit: Double) -> Color {
        let c = resolve(in: EnvironmentValues())
        let r = Double(c.linearRed), g = Double(c.linearGreen), b = Double(c.linearBlue)
        let light = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let share = light > limit ? limit / light : 1
        return Color(.sRGBLinear, red: r * share, green: g * share, blue: b * share)
    }
}

/// The space's colour for whatever sets none nearer, and its controls' tint.
struct VegaRoot: ViewModifier {
    func body(content: Content) -> some View {
        let accent = VegaTheme.shared.accent
        content
            .tint(NookDesign.Surface.accent)
            .transformEnvironment(\.vegaSpaceAccent) { if $0 == nil { $0 = accent } }
    }
}
