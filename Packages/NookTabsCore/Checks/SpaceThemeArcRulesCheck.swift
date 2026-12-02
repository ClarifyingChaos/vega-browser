// Licensed under GPL-3.0. See LICENSE.
// swiftc Packages/NookTabsCore/Sources/NookTabsCore/*.swift Packages/NookTabsCore/Checks/SpaceThemeArcRulesCheck.swift -o /tmp/theme-arc && /tmp/theme-arc
import Foundation

@main
struct SpaceThemeArcRulesCheck {
    static func main() throws {
        // Presets arrive in Display P3: grays land on the neutral center, a saturated red keeps its hue.
        precondition(SpaceTheme.Point(rgb: ThemeRGB(displayP3: 0.5, 0.5, 0.5)).saturation < 0.01)
        let red = SpaceTheme.Point(rgb: ThemeRGB(displayP3: 0.9, 0.2, 0.2))
        precondition(red.saturation > 0.5 && abs(red.hue - 29) < 15)

        // Grey presets: nine tones give nine distinct chromes, in one appearance.
        let greys = [1.0, 0.9, 0.8, 0.7, 0.5, 0.4, 0.2, 0.1, 0.0].map { SpaceTheme(points: [.init(x: 0.5, y: 0.5, tone: $0)]).stops(dark: true)[0] }
        precondition(Set(greys).count == 9)
        print("ok")
    }
}
