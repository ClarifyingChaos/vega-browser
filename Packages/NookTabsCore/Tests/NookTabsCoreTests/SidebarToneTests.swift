// Licensed under GPL-3.0. See LICENSE.
import Testing
@testable import NookTabsCore

struct SidebarToneTests {
    /// Contrast of white text on `ground`, as WCAG measures it.
    private func contrast(_ ground: ThemeRGB) -> Double { 1.05 / (ground.luminance + 0.05) }

    @Test func whiteTextReadsOnEveryLightGroundAtTheUsualStrength() {
        for hex in ["#14808C", "#6C57C9", "#C9731F", "#FFE45C", "#FFFFFF", "#A8E6CF", "#000000"] {
            let ground = SidebarTone.ground(ThemeRGB(hex: hex)!, dark: false, strength: 0.65)
            #expect(contrast(ground.top) >= 3, "\(hex) top")
            #expect(contrast(ground.bottom) >= 2.3, "\(hex) bottom")
        }
    }

    @Test func darkGroundStaysDarkAtFullStrength() {
        let ground = SidebarTone.ground(ThemeRGB(r: 1, g: 1, b: 1), dark: true, strength: 1)
        #expect(contrast(ground.top) >= 4.5)
    }
}
