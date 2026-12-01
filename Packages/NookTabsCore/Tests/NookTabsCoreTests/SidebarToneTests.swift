// Licensed under GPL-3.0. See LICENSE.
import Testing
@testable import NookTabsCore

struct SidebarToneTests {
    /// Contrast of white text on `ground`, as WCAG measures it.
    private func contrast(_ ground: ThemeRGB) -> Double { 1.05 / (ground.luminance + 0.05) }

    @Test func whiteTextReadsOnEveryLightGroundAtAnyStrength() {
        for strength in [0.4, 0.65, 1.0] {
          for hex in ["#14808C", "#6C57C9", "#C9731F", "#FFE45C", "#FFFFFF", "#A8E6CF", "#000000"] {
            let ground = SidebarTone.ground(ThemeRGB(hex: hex)!, dark: false, strength: strength)
            // The faintest tint is 88% white; at 5.5:1 for full white it still passes 4.5:1.
            #expect(contrast(ground.top) >= 5.5, "\(hex) top \(strength)")
            #expect(contrast(ground.bottom) >= 5.5, "\(hex) bottom \(strength)")
          }
        }
    }

    @Test func darkGroundStaysDarkAtFullStrength() {
        let ground = SidebarTone.ground(ThemeRGB(r: 1, g: 1, b: 1), dark: true, strength: 1)
        #expect(contrast(ground.top) >= 4.5)
    }
}
