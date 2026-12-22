// Licensed under GPL-3.0. See LICENSE.
import SwiftUI
import Foundation
#if canImport(AppKit)
import AppKit
#endif

struct AppColors {
    static let textPrimary = Color(nsColor: .labelColor)
    static let textSecondary = Color(nsColor: .secondaryLabelColor)
    static let textTertiary = Color(nsColor: .tertiaryLabelColor)

}

extension Color {
    func toHexString(includeAlpha: Bool = false) -> String? {
        let ns = NSColor(self)
        return ns.toHexString(includeAlpha: includeAlpha)
    }
    
    var perceivedBrightness: CGFloat {
            guard let nsColor = NSColor(self).usingColorSpace(.sRGB) else { return 0.5 }
            var r: CGFloat = 0
            var g: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0
            nsColor.getRed(&r, green: &g, blue: &b, alpha: &a)

            if a <= 0.01 { return 1.0 }

            let brightness = (0.299 * r + 0.587 * g + 0.114 * b)
            return brightness * a + (1 - a)
        }

        var isPerceivedDark: Bool {
            perceivedBrightness < 0.6
        }
}

extension NSColor {
    func toHexString(includeAlpha: Bool = false) -> String? {
        guard let rgb = usingColorSpace(.sRGB) else { return nil }
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        rgb.getRed(&r, green: &g, blue: &b, alpha: &a)
        let ri = Int(round(r * 255))
        let gi = Int(round(g * 255))
        let bi = Int(round(b * 255))
        if includeAlpha {
            let ai = Int(round(a * 255))
            return String(format: "#%02X%02X%02X%02X", ai, ri, gi, bi)
        } else {
            return String(format: "#%02X%02X%02X", ri, gi, bi)
        }
    }

    var perceivedBrightness: CGFloat {
        guard let rgb = usingColorSpace(.sRGB) else { return 0.5 }
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        rgb.getRed(&r, green: &g, blue: &b, alpha: &a)

        if a <= 0.01 { return 1.0 }

        let brightness = (0.299 * r + 0.587 * g + 0.114 * b)
        return brightness * a + (1 - a)
    }

    var isPerceivedDark: Bool {
        perceivedBrightness < 0.6
    }
}

extension NSColor {
    /// `#RRGGBB` or `RRGGBB`; nil for anything else.
    convenience init?(hex: String) {
        var hexString = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if hexString.hasPrefix("#") {
            hexString.removeFirst()
        }

        guard hexString.count == 6 else { return nil }

        var rgbValue: UInt64 = 0
        guard Scanner(string: hexString).scanHexInt64(&rgbValue) else { return nil }

        let red = CGFloat((rgbValue & 0xFF0000) >> 16) / 255.0
        let green = CGFloat((rgbValue & 0x00FF00) >> 8) / 255.0
        let blue = CGFloat(rgbValue & 0x0000FF) / 255.0

        self.init(red: red, green: green, blue: blue, alpha: 1.0)
    }
}

extension Color {
    /// This colour taken at least 70% of the way to white or black, and on until it reads on the plain colour: `ratio` is
    /// the contrast wanted, as WCAG counts it. To whichever stands out more, or to white wherever white is enough.
    func readableShade(ratio: Double, preferringWhite: Bool = false) -> Color {
        let parts = { (color: NSColor) -> [CGFloat] in
            color.usingColorSpace(.deviceRGB).map { [$0.redComponent, $0.greenComponent, $0.blueComponent] } ?? [0, 0, 0]
        }
        let light = { (color: NSColor) -> CGFloat in
            let c: [CGFloat] = parts(color).map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] + 0.05
        }
        let plain = NSColor(self), own = parts(plain), ground = light(plain), white = 1.05 / ground
        let toWhite = preferringWhite ? white >= ratio : white >= ground / 0.05
        // Calibrated: what the buttons have always been drawn in, a little lighter than sRGB.
        let shade = { (share: CGFloat) -> NSColor in
            let c = own.map { $0 * (1 - share) + (toWhite ? share : 0) }
            return NSColor(calibratedRed: c[0], green: c[1], blue: c[2], alpha: plain.alphaComponent * (1 - share) + share)
        }
        var low: CGFloat = 0.7, high: CGFloat = 1
        for _ in 0..<5 {
            let middle = (low + high) / 2, text = light(shade(middle))
            if max(text, ground) / min(text, ground) >= ratio { high = middle } else { low = middle }
        }
        return Color(nsColor: shade(high))
    }
}
