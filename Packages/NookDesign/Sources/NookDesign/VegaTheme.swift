// Licensed under GPL-3.0. See LICENSE.
//
//  VegaTheme.swift
//  NookDesign
//
//  The colour all of Vega is drawn in: that of the space in front. Windows, panels, dialogs and controls
//  take their shades from it, so nothing of Vega's carries a colour of its own.
//

import Observation
import Foundation
import SwiftUI

@Observable
public final class VegaTheme {
    /// Written on the main thread, as the window in front changes space.
    nonisolated(unsafe) public static let shared = VegaTheme()
    /// Vega's teal until a window says otherwise.
    public var accent = Color(hex: "#528B9D")
}

/// Tones already worked out: the same few are asked for on every draw.
private final class ToneCache: @unchecked Sendable {
    static let shared = ToneCache()
    private let lock = NSLock()
    private var found: [String: Color] = [:]

    func colour(_ key: String, _ make: () -> Color) -> Color {
        lock.lock()
        defer { lock.unlock() }
        if let colour = found[key] { return colour }
        // A colour being dragged in the theme editor makes many; start again rather than grow.
        if found.count > 2000 { found.removeAll() }
        let colour = make()
        found[key] = colour
        return colour
    }
}

public extension Color {
    /// This space colour's window ground: see `VegaPalette.ground`.
    func ground(dark: Bool, strength: Double, depth: Double = 0) -> Color {
        let c = resolve(in: EnvironmentValues())
        return ToneCache.shared.colour("\(c.red) \(c.green) \(c.blue) ground \(dark) \(strength) \(depth)") {
            let t = VegaPalette(red: Double(c.red), green: Double(c.green), blue: Double(c.blue)).ground(dark ? 17 + 10 * depth : min(99, 94 - 8 * depth), strength: strength)
            return Color(.sRGB, red: t.red, green: t.green, blue: t.blue)
        }
    }

    /// One tone of this space colour: see `VegaPalette`.
    func tone(_ role: VegaPalette.Role, _ tone: Double) -> Color {
        let c = resolve(in: EnvironmentValues())
        return ToneCache.shared.colour("\(c.red) \(c.green) \(c.blue) \(role) \(tone)") {
            let t = VegaPalette(red: Double(c.red), green: Double(c.green), blue: Double(c.blue)).tone(role, tone)
            return Color(.sRGB, red: t.red, green: t.green, blue: t.blue)
        }
    }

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
