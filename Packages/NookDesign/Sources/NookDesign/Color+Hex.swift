// Licensed under GPL-3.0. See LICENSE.
//
//  Color+Hex.swift
//  NookDesign
//
//  `#RGB`, `#RRGGBB` and `#AARRGGBB`, the spelling space accents are stored in.
//

import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

extension Color {
    public init(hex: String) {
        let hex = hex.trimmingCharacters(
            in: CharacterSet.alphanumerics.inverted
        )
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a: UInt64
        let r: UInt64
        let g: UInt64
        let b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (
                255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17
            )
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (
                int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF
            )
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

/// A colour as the picker moves it. Kept beside the hex, which forgets the hue of a grey.
public struct HSB: Equatable, Sendable {
    public var hue: Double, saturation: Double, brightness: Double

    public init(_ color: Color) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
        #if os(macOS)
        NSColor(color).usingColorSpace(.sRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
        #else
        UIColor(color).getHue(&h, saturation: &s, brightness: &b, alpha: nil)
        #endif
        (hue, saturation, brightness) = (h, s, b)
    }

    /// `#RRGGBB`, which `Color(hex:)` reads back.
    public var hex: String {
        let part = { (n: Double) -> Int in
            let k = (n + hue * 6).truncatingRemainder(dividingBy: 6)
            let value = brightness - brightness * saturation * max(0, min(k, 4 - k, 1))
            return Int((max(0, min(1, value)) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", part(5), part(3), part(1))
    }

    /// A typed code: six hex digits, with or without the #.
    public static func code(_ text: String) -> String? {
        let digits = text.trimmingCharacters(in: .whitespaces).drop { $0 == "#" }
        return digits.count == 6 && digits.allSatisfy(\.isHexDigit) ? "#" + digits.uppercased() : nil
    }
}
