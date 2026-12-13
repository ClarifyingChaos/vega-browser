// Licensed under GPL-3.0. See LICENSE.
import Foundation

/// What a sidebar is painted with, from a space's theme: the colours behind it, and the words, icons and surfaces on it, worked
/// out so they can be read whatever desktop shows through.
public struct SpaceChrome: Hashable, Sendable {
    /// White or black, laid over what is under it.
    public struct Tint: Hashable, Sendable {
        public var white: Bool
        public var opacity: Double
    }

    public var dark: Bool
    public var stops: [ThemeRGB]
    /// How much of the space's colour covers the blurred desktop, as in Arc: 20% to 75%.
    public var opacity: Double
    /// White, or black when dark, between the desktop and the colour.
    public var veil: Double
    /// The same over the colour: only where a colour leaves words too little room.
    public var scrim: Double
    public var ink: ThemeRGB
    /// The quieter words, as a share of `ink`.
    public var inkSecondary: Double
    /// Folder icons and dots: the space's hue, as light or dark as it takes to stand out.
    public var mark: ThemeRGB
    public var tile: Tint
    public var selection: Tint
    public var well: Tint
    /// The darkest and lightest an icon can find itself on, as luminance.
    public var backdrop: ClosedRange<Double>

    /// The least contrast of words and icons, and how many tones (0 to 100) a surface is from what it sits on.
    static let words = 4.5, icons = 3.0, tileStep = 5.0, selectionStep = 10.0, wellStep = 4.0
    /// What the blurred desktop is painted as where it does not show: Reduce Transparency, a floating sidebar, a preview.
    public static func base(dark: Bool) -> ThemeRGB { ThemeRGB(hex: dark ? "#272727" : "#E3E3E3")! }
    /// macOS's blur over a black, grey, white, red, blue and yellow desktop, measured.
    private static let desktops = (
        light: ["#C9C9C9", "#DDDDDD", "#E3E3E3", "#E4CCCB", "#CBCBE4", "#E4E4CC"].map { ThemeRGB(hex: $0)! },
        dark: ["#272727", "#3C3C3C", "#545454", "#542828", "#282854", "#555528"].map { ThemeRGB(hex: $0)! })

    /// `darker`: a private window's, every colour a darker shade so it is never taken for a regular window.
    public init(_ theme: SpaceTheme, dark: Bool, darker: Bool = false) {
        let key = Key(points: theme.points, style: theme.style, intensity: theme.intensity, dark: dark, darker: darker)
        self = Cache.shared.value(key) {
            let stops = theme.stops(dark: dark)
            return SpaceChrome(stops: darker ? stops.map { let c = $0.oklch; return OKLCH(l: c.l * 0.55, c: c.c * 0.85, h: c.h).rgb } : stops,
                               dark: dark, intensity: theme.intensity)
        }
    }

    init(stops: [ThemeRGB], dark: Bool, intensity: Double) {
        self.dark = dark
        self.stops = stops
        opacity = 0.2 + 0.55 * intensity
        veil = min(opacity, 0.5) * (dark ? 0.35 : 1)

        let white = ThemeRGB(r: 1, g: 1, b: 1), black = ThemeRGB(r: 0, g: 0, b: 0)
        let inkward = dark ? white : black, away = dark ? black : white
        var painted: [ThemeRGB] = []
        for desktop in dark ? Self.desktops.dark : Self.desktops.light {
            for colour in Self.mixes(of: stops) { painted.append(desktop.mixed(away, veil).mixed(colour, opacity)) }
        }
        let key = stops[0].oklch
        let wanted = (dark ? OKLCH(l: 0.96, c: min(key.c, 0.02), h: key.h) : OKLCH(l: 0.25, c: min(key.c, 0.06), h: key.h)).rgb

        // A colour that leaves too little room gives way a step at a time. At the last step all is black or white, which always passes.
        var step = 0.0
        while true {
            let under = painted.map { $0.mixed(away, step) }
            let ink = under.allSatisfy { wanted.contrast($0) >= 7 } ? wanted : inkward
            if under.allSatisfy({ ink.contrast($0) >= Self.words }),
               let tile = Self.surface(on: under, by: Self.tileStep, ink: ink, toward: [inkward, away]),
               let selection = Self.surface(on: under, by: Self.selectionStep, ink: ink, toward: [inkward, away]),
               let well = Self.surface(on: under, by: Self.wellStep, ink: ink, toward: [away, inkward]) {
                let all = under + [tile, selection, well].flatMap { tint in under.map { $0.mixed(tint.white ? white : black, tint.opacity) } }
                var second = 0.5
                while second < 1, !all.allSatisfy({ $0.mixed(ink, second).contrast($0) >= Self.words }) { second += 0.02 }
                var mark = ink
                for lightness in stride(from: dark ? 0.7 : 0.55, through: dark ? 1.0 : 0, by: dark ? 0.02 : -0.02) {
                    let colour = OKLCH(l: lightness, c: min(key.c, 0.12), h: key.h).rgb
                    if all.allSatisfy({ colour.contrast($0) >= Self.icons }) { mark = colour; break }
                }
                (scrim, self.ink, inkSecondary, self.mark) = (step, ink, min(1, second), mark)
                (self.tile, self.selection, self.well) = (tile, selection, well)
                let light = all.map(\.luminance)
                backdrop = light.min()!...light.max()!
                return
            }
            precondition(step < 1, "black on white always reads")
            step = min(1, step + 0.04)
        }
    }

    /// Every colour a gradient shows: its own, each pair's middle, and the middle of all.
    static func mixes(of stops: [ThemeRGB]) -> [ThemeRGB] {
        guard stops.count > 1 else { return stops }
        var all = stops
        for i in stops.indices { for j in stops.indices where j > i { all.append(stops[i].mixed(stops[j], 0.5)) } }
        let n = Double(stops.count)
        all.append(ThemeRGB(r: stops.map(\.r).reduce(0, +) / n, g: stops.map(\.g).reduce(0, +) / n, b: stops.map(\.b).reduce(0, +) / n))
        return all
    }

    /// The faintest tint that sets a surface `tones` off everything under it and leaves words readable.
    private static func surface(on under: [ThemeRGB], by tones: Double, ink: ThemeRGB, toward: [ThemeRGB]) -> Tint? {
        for colour in toward {
            for opacity in stride(from: 0.03, through: 0.6, by: 0.01) {
                let on = under.map { $0.mixed(colour, opacity) }
                if zip(on, under).allSatisfy({ abs($0.tone - $1.tone) >= tones }), on.allSatisfy({ ink.contrast($0) >= words }) {
                    return Tint(white: colour.r == 1, opacity: opacity)
                }
            }
        }
        return nil
    }

    /// Whether an icon melts into what it sits on: nine tenths of what is drawn is too near it. `pixels` are luminance and alpha.
    public static func hides(_ pixels: [(luminance: Double, alpha: Double)], on backdrop: ClosedRange<Double>) -> Bool {
        var drawn = 0.0, lost = 0.0
        for pixel in pixels where pixel.alpha > 0.1 {
            let nearest = min(max(pixel.luminance, backdrop.lowerBound), backdrop.upperBound)
            let contrast = (max(nearest, pixel.luminance) + 0.05) / (min(nearest, pixel.luminance) + 0.05)
            drawn += pixel.alpha
            if contrast < 1.6 { lost += pixel.alpha }
        }
        return drawn > 0 && lost / drawn > 0.9
    }

    private struct Key: Hashable { let points: [SpaceTheme.Point], style: SpaceTheme.Style, intensity: Double, dark: Bool, darker: Bool }

    /// Asked for on every draw; worked out once.
    private final class Cache: @unchecked Sendable {
        static let shared = Cache()
        private let lock = NSLock()
        private var found: [Key: SpaceChrome] = [:]

        func value(_ key: Key, _ make: () -> SpaceChrome) -> SpaceChrome {
            lock.lock()
            defer { lock.unlock() }
            if let chrome = found[key] { return chrome }
            // A colour being dragged makes many; start again rather than grow.
            if found.count > 200 { found.removeAll() }
            let chrome = make()
            found[key] = chrome
            return chrome
        }
    }
}

extension ThemeRGB {
    func mixed(_ other: ThemeRGB, _ share: Double) -> ThemeRGB {
        ThemeRGB(r: r + (other.r - r) * share, g: g + (other.g - g) * share, b: b + (other.b - b) * share)
    }

    /// WCAG contrast, 1 to 21.
    func contrast(_ other: ThemeRGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Perceived lightness, 0 to 100.
    var tone: Double {
        let y = luminance
        return y > 0.008856 ? 116 * cbrt(y) - 16 : 903.3 * y
    }
}
