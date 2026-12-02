// Licensed under GPL-3.0. See LICENSE.
import Foundation
import Testing
@testable import NookTabsCore

struct SpaceThemeTests {
    @Test func canvasPointRoundTripsHueAndSaturation() {
        for hue in stride(from: 0.0, to: 360, by: 37) {
            let p = SpaceTheme.Point(hue: hue, saturation: 0.7)
            #expect(abs(p.hue - hue) < 1e-6)
            #expect(abs(p.saturation - 0.7) < 1e-6)
        }
        #expect(SpaceTheme.Point.center.saturation == 0)
    }

    @Test func pointsClampToCanvas() {
        let p = SpaceTheme.Point(x: -2, y: 5)
        #expect(p.x == 0 && p.y == 1)
        #expect(SpaceTheme.Point(hue: 90, saturation: 4).saturation <= 1)
    }

    /// Words, quiet words, icons and surfaces on every kind of theme, over every desktop.
    @Test func everyThemeCanBeRead() {
        let white = ThemeRGB(r: 1, g: 1, b: 1), black = ThemeRGB(r: 0, g: 0, b: 0)
        for dark in [true, false] {
            let away = dark ? black : white
            let desktops = (dark ? ["#272727", "#545454", "#542828", "#282854", "#555528"] : ["#C9C9C9", "#E3E3E3", "#E4CCCB", "#CBCBE4", "#E4E4CC"]).map { ThemeRGB(hex: $0)! }
            for hue in stride(from: 0.0, to: 360, by: 30) {
                for (saturation, tone) in [(0.0, nil), (0, 0), (0, 0.5), (0, 1), (0.5, nil), (1, nil), (1, 0), (1, 1)] as [(Double, Double?)] {
                    var key = SpaceTheme.Point(hue: hue, saturation: saturation)
                    key.tone = tone
                    // Alone, beside its own neighbour and opposite, and beside the far ends of lightness.
                    let seconds: [SpaceTheme.Point?] = [nil, .init(hue: hue + 40, saturation: 1), .init(hue: hue + 180, saturation: 0.6),
                                                        .init(x: 0.5, y: 0.5, tone: 0), .init(x: 0.9, y: 0.4, tone: 1)]
                    for second in seconds {
                        for (intensity, style) in [(0.0, .plain), (0.5, .glow), (1, .mesh)] as [(Double, SpaceTheme.Style)] {
                            let theme = SpaceTheme(points: [key] + (second.map { [$0] } ?? []), intensity: intensity, style: style)
                            let chrome = SpaceChrome(theme, dark: dark)
                            for desktop in desktops {
                                for stop in SpaceChrome.mixes(of: chrome.stops) {
                                    let under = desktop.mixed(away, chrome.veil).mixed(stop, chrome.opacity).mixed(away, chrome.scrim)
                                    for (tint, step) in [(nil, 0), (chrome.tile, 5), (chrome.selection, 10), (chrome.well, 4)] as [(SpaceChrome.Tint?, Double)] {
                                        let on = tint.map { under.mixed($0.white ? white : black, $0.opacity) } ?? under
                                        #expect(chrome.ink.contrast(on) >= 4.5 && on.mixed(chrome.ink, chrome.inkSecondary).contrast(on) >= 4.499)
                                        #expect(chrome.mark.contrast(on) >= 3 && abs(on.tone - under.tone) >= step - 0.01)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func iconsThatMeltIntoTheirTileAreFound() {
        let dark = SpaceChrome(SpaceTheme(points: [.init(hue: 250, saturation: 0.6)]), dark: true).backdrop
        let light = SpaceChrome(SpaceTheme(points: [.init(hue: 250, saturation: 0.6)]), dark: false).backdrop
        func icon(_ luminance: Double, part other: Double? = nil) -> [(luminance: Double, alpha: Double)] {
            (0..<100).map { ($0 < 30 ? other ?? luminance : luminance, $0 < 80 ? 1 : 0) }
        }
        // A black mark on a dark sidebar, a white one on a light: the other way round, or with a part that shows, is left alone.
        #expect(SpaceChrome.hides(icon(0), on: dark) && SpaceChrome.hides(icon(1), on: light))
        #expect(!SpaceChrome.hides(icon(1), on: dark) && !SpaceChrome.hides(icon(0), on: light))
        #expect(!SpaceChrome.hides(icon(0, part: 1), on: dark) && !SpaceChrome.hides(icon(0.35), on: dark))
        #expect(!SpaceChrome.hides([(0, 0)], on: dark))
    }

    @Test func everyControlChangesWhatIsPainted() {
        let base = SpaceTheme(points: [.init(hue: 40, saturation: 0.7)], intensity: 0.5, style: .diagonal)
        func changed(_ edit: (inout SpaceTheme) -> Void) -> SpaceChrome { var t = base; edit(&t); return SpaceChrome(t, dark: true) }
        let painted = [SpaceChrome(base, dark: true), changed { $0.points[0] = .init(hue: 200, saturation: 0.7) }, changed { $0.points[0] = .init(hue: 40, saturation: 0.3) },
                       changed { $0.intensity = 0.9 }, changed { $0.addColor() }, changed { $0.addColor(); $0.points[1] = .init(hue: 300, saturation: 0.4) },
                       changed { $0.style = .plain }, changed { $0.points[0].tone = 0.2 }, SpaceChrome(base, dark: false)]
        #expect(Set(painted).count == painted.count)
    }

    @Test func accentHexSeedsTheSameColor() throws {
        let hex = "#D6603A"
        let theme = SpaceTheme(accentHex: hex)
        let original = try #require(ThemeRGB(hex: hex))
        let back = SpaceTheme.accentColor(theme.points[0])
        // Same hue family: the accent is re-derived at a fixed lightness, so compare hue only.
        #expect(abs(back.oklch.h - original.oklch.h) < 2)
        #expect(ThemeRGB(hex: "nonsense") == nil)
    }

    @Test func oneOrTwoColorsEachFree() throws {
        #expect(SpaceTheme(points: []).points.count == 1)
        #expect(SpaceTheme(points: [.center, .center, .center]).points.count == 2)
        var theme = SpaceTheme(points: [.init(hue: 10, saturation: 0.8)])
        theme.addColor()
        #expect(theme.points.count == 2 && theme.style == .diagonal && theme.points[0] != theme.points[1])
        let second = theme.points[1]
        theme.points[0] = .init(hue: 200, saturation: 0.5)
        #expect(theme.points[1] == second)
        theme.addColor()
        #expect(theme.points.count == 2)
        #expect(try JSONDecoder().decode(SpaceTheme.self, from: JSONEncoder().encode(theme)) == theme)
        // Three linked colors and one lightness, as 1.9.13 saved them: the first two stay where they were.
        let old = #"{"points":[{"x":0.9,"y":0.5},{"x":0.5,"y":0.1},{"x":0.1,"y":0.5}],"wheel":"complementary","colorCount":3,"tone":0.3,"intensity":0.4}"#
        let kept = try JSONDecoder().decode(SpaceTheme.self, from: Data(old.utf8))
        #expect(kept.points == [.init(x: 0.9, y: 0.5, tone: 0.3), .init(x: 0.5, y: 0.1, tone: 0.3)] && kept.style == .diagonal)
    }

    @Test func decodingToleratesUnknownValues() throws {
        let json = #"{"points":[{"x":0.2,"y":0.3}],"mode":"sepia","intensity":"high","grain":0.4,"overlay":"tweed"}"#
        let theme = try JSONDecoder().decode(SpaceTheme.self, from: Data(json.utf8))
        #expect(theme.intensity == 0.6 && theme.points.count == 1 && theme.style == .plain)
        // A space saved before themes existed still decodes.
        let saved = SpaceRecord(name: "A", icon: "", accentHex: "#3A8FA3", order: OrderKey("m"))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        object["theme"] = nil
        let record = try JSONDecoder().decode(SpaceRecord.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(record.theme == nil)
    }

    @Test func setThemeDerivesAccent() throws {
        var f = Fixture()
        let theme = SpaceTheme(points: [.init(hue: 150, saturation: 1)])
        try f.tree.setTheme(f.spaceA, theme: theme, now: fixedNow)
        let space = try #require(f.tree.space(f.spaceA))
        #expect(space.theme == theme)
        #expect(space.accentHex == SpaceTheme.accentColor(theme.points[0]).hex)
    }
}
