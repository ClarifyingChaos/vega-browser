// Licensed under GPL-3.0. See LICENSE.
import Foundation

/// The sidebar's ground, from a space's colour: "Vivid" in light, "Deep tint" in dark.
public enum SidebarTone {
    /// White text sits on the light ground, so a pale colour is deepened until it reads.
    static let lightestBase = 0.3

    public static func base(_ colour: ThemeRGB) -> ThemeRGB {
        var out = colour
        while out.luminance > lightestBase { out = mix(out, black, 0.05) }
        return out
    }

    /// Top and bottom of the ground. `strength` is how much of the colour it carries, 0...1.
    public static func ground(_ colour: ThemeRGB, dark: Bool, strength: Double) -> (top: ThemeRGB, bottom: ThemeRGB) {
        if dark {
            let deep = mix(ThemeRGB(r: 20 / 255, g: 20 / 255, b: 22 / 255), colour, 0.36 * strength)
            return (deep, deep)
        }
        let base = base(colour)
        let top = mix(mix(white, base, min(1, 0.6 + 0.5 * strength)), black, 0.04)
        return (top, mix(white, base, min(1, 0.45 + 0.5 * strength)))
    }

    static let white = ThemeRGB(r: 1, g: 1, b: 1), black = ThemeRGB(r: 0, g: 0, b: 0)

    static func mix(_ a: ThemeRGB, _ b: ThemeRGB, _ t: Double) -> ThemeRGB {
        ThemeRGB(r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t)
    }
}
