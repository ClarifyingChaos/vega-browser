// Licensed under GPL-3.0. See LICENSE.
// swiftc Packages/NookDesign/Sources/NookDesign/VegaPalette.swift Packages/NookDesign/Checks/VegaPaletteCheck.swift -o /tmp/vp && /tmp/vp

import Foundation

/// Against the design sheet's own colours, which Material's library worked out.
@main
struct VegaPaletteCheck {
    static func main() {
        func channels(_ hex: Int) -> [Int] { [hex >> 16, (hex >> 8) & 255, hex & 255] }
        func check(_ seed: Int, _ role: VegaPalette.Role, _ tone: Double, _ want: Int) {
            let s = channels(seed).map { Double($0) / 255 }
            let c = VegaPalette(red: s[0], green: s[1], blue: s[2]).tone(role, tone)
            let got = [c.red, c.green, c.blue].map { Int(($0 * 255).rounded()) }
            precondition(zip(got, channels(want)).allSatisfy { abs($0 - $1) <= 1 }, "\(role) \(tone): \(got), not \(channels(want))")
        }
        check(0x528B9D, .surface, 17, 0x232B2E)
        check(0x528B9D, .selection, 38, 0x475D65)
        check(0x528B9D, .accent, 45, 0x1D748A)
        check(0xF2541B, .accent, 28, 0x6C311D)
        check(0xF2541B, .surface, 94, 0xFFE9E3)
        check(0xF2541B, .danger, 42, 0xC1211F)
        check(0x7C7C7C, .surface, 11, 0x1D1D1D)   // a grey space stays grey
        print("VegaPaletteCheck passed")
    }
}
