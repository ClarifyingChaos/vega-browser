// Licensed under GPL-3.0. See LICENSE.
//
// swiftc -parse-as-library Packages/NookDesign/Sources/NookDesign/Color+Hex.swift scripts/tests/ColourCodeCheck.swift -o /tmp/colour-code-check && /tmp/colour-code-check
//
// The colour picker's codes: a colour survives the trip through hue, saturation and brightness, and only a
// six-digit code is taken from what is typed.

import SwiftUI

@main
struct ColourCodeCheck {
    static func main() {
        for hex in ["#000000", "#FFFFFF", "#808080", "#FF0000", "#00FF00", "#0000FF", "#528B9D", "#3B82F6", "#FF00FE"] {
            let back = HSB(Color(hex: hex)).hex
            precondition(back == hex, "\(hex) came back as \(back)")
        }
        precondition(HSB.code("528b9d") == "#528B9D")
        precondition(HSB.code(" #528B9D ") == "#528B9D")
        for bad in ["", "#", "#528B9", "#528B9DD", "#52 B9D", "#GGGGGG", "#FFF"] {
            precondition(HSB.code(bad) == nil, "took \(bad)")
        }
        print("ColourCodeCheck passed")
    }
}
