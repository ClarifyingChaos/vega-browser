// Licensed under GPL-3.0. See LICENSE.
//
//  VegaPalette.swift
//  NookDesign
//
//  Vega's colours from the space's own: each is one tone (perceived lightness, 0 to 100) of the space's hue, so words keep
//  their contrast in every space. The colour model is CAM16, as Material 3 uses; a check compares it with the design sheet.
//

import Foundation

public struct VegaPalette: Sendable {
    public enum Role: Sendable { case surface, ink, accent, selection, mark, danger }

    private let hue: Double
    private let grey: Bool

    /// From sRGB, 0 to 1.
    public init(red: Double, green: Double, blue: Double) {
        let cam = Cam16.from(Cam16.linear(red), Cam16.linear(green), Cam16.linear(blue))
        hue = cam.hue
        // A grey space stays grey: with almost no colour to start from, any scheme would invent a hue.
        grey = cam.chroma < 8
    }

    /// The ground a window is painted in. `strength`, 0 to 1, is how much of the space's hue it carries; at 0.65, where it
    /// starts, it is the surface every panel has.
    public func ground(_ tone: Double, strength: Double) -> (red: Double, green: Double, blue: Double) {
        let s = min(max(strength, 0), 1)
        return Cam16.solve(hue: hue, chroma: grey ? 0 : s <= 0.65 ? 8 * s / 0.65 : 8 + 28 * (s - 0.65) / 0.35, tone: tone)
    }

    /// sRGB, 0 to 1.
    public func tone(_ role: Role, _ tone: Double) -> (red: Double, green: Double, blue: Double) {
        switch role {
        case .danger: return Cam16.solve(hue: 25, chroma: 84, tone: tone)
        case .accent: return Cam16.solve(hue: hue, chroma: grey ? 0 : 36, tone: tone)
        case .selection: return Cam16.solve(hue: hue, chroma: grey ? 0 : 16, tone: tone)
        case .mark: return Cam16.solve(hue: grey ? hue : (hue + 60).truncatingRemainder(dividingBy: 360), chroma: grey ? 0 : 24, tone: tone)
        case .surface: return Cam16.solve(hue: hue, chroma: grey ? 0 : 8, tone: tone)
        case .ink: return Cam16.solve(hue: hue, chroma: grey ? 0 : 6, tone: tone)
        }
    }
}

/// CAM16 in Material's standard viewing conditions.
enum Cam16 {
    private static let n = 18.418651851244416 / 100, aw = 29.980997194447333, nbb = 1.0169191804458757
    private static let z = 1.909169568483652, fl = 0.3884814537800353
    private static let d = [1.02117770275752, 0.9863077294280124, 0.9339605082802299]
    private static let c = 0.69, nc = 1.0

    static func linear(_ v: Double) -> Double { v <= 0.040449936 ? v / 12.92 * 100 : pow((v + 0.055) / 1.055, 2.4) * 100 }
    private static func gamma(_ v: Double) -> Double {
        let v = min(max(v / 100, 0), 1)
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }
    private static func luminance(tone: Double) -> Double {
        let f = (tone + 16) / 116
        return 100 * (f * f * f > 216.0 / 24389 ? f * f * f : (116 * f - 16) / (24389.0 / 27))
    }

    /// Hue and chroma of a linear RGB colour, 0 to 100.
    static func from(_ r: Double, _ g: Double, _ b: Double) -> (hue: Double, chroma: Double) {
        let x = 0.41233895 * r + 0.35762064 * g + 0.18051042 * b
        let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let w = 0.01932141 * r + 0.11916382 * g + 0.95034478 * b
        let cone = [0.401288 * x + 0.650173 * y - 0.051461 * w, -0.250268 * x + 1.204414 * y + 0.045854 * w, -0.002079 * x + 0.048952 * y + 0.953127 * w]
        let a = zip(cone, d).map { v, k -> Double in
            let t = pow(fl * abs(v * k) / 100, 0.42)
            return (v < 0 ? -1 : 1) * 400 * t / (t + 27.13)
        }
        let p = (11 * a[0] - 12 * a[1] + a[2]) / 11, q = (a[0] + a[1] - 2 * a[2]) / 9
        let u = (20 * a[0] + 20 * a[1] + 21 * a[2]) / 20, p2 = (40 * a[0] + 20 * a[1] + a[2]) / 20
        var hue = atan2(q, p) * 180 / .pi
        if hue < 0 { hue += 360 }
        let j = 100 * pow(p2 * nbb / aw, c * z)
        let e = 0.25 * (cos((hue < 20.14 ? hue + 360 : hue) * .pi / 180 + 2) + 3.8)
        let t = 50000.0 / 13 * e * nc * nbb * hypot(p, q) / (u + 0.305)
        return (hue, pow(t, 0.9) * pow(1.64 - pow(0.29, n), 0.73) * sqrt(j / 100))
    }

    /// Linear RGB of a lightness, chroma and hue.
    private static func rgb(_ j: Double, _ chroma: Double, _ hue: Double) -> (Double, Double, Double) {
        let alpha = chroma == 0 || j == 0 ? 0 : chroma / sqrt(j / 100)
        let t = pow(alpha / pow(1.64 - pow(0.29, n), 0.73), 1 / 0.9)
        let h = hue * .pi / 180
        let p1 = 0.25 * (cos(h + 2) + 3.8) * (50000.0 / 13) * nc * nbb
        let p2 = aw * pow(j / 100, 1 / c / z) / nbb
        let g = 23 * (p2 + 0.305) * t / (23 * p1 + 11 * t * cos(h) + 108 * t * sin(h))
        let a = g * cos(h), b = g * sin(h)
        let cone = zip([(460 * p2 + 451 * a + 288 * b) / 1403, (460 * p2 - 891 * a - 261 * b) / 1403, (460 * p2 - 220 * a - 6300 * b) / 1403], d).map { v, k -> Double in
            (v < 0 ? -1 : 1) * (100 / fl) * pow(max(0, 27.13 * abs(v) / (400 - abs(v))), 1 / 0.42) / k
        }
        let x = 1.86206786 * cone[0] - 1.01125463 * cone[1] + 0.14918677 * cone[2]
        let y = 0.38752654 * cone[0] + 0.62144744 * cone[1] - 0.00897398 * cone[2]
        let w = -0.01584150 * cone[0] - 0.03412294 * cone[1] + 1.04996444 * cone[2]
        return (3.2413774792388685 * x - 1.5376652402851851 * y - 0.49885366846268053 * w,
                -0.9691452513005321 * x + 1.8758853451067872 * y + 0.04156585616912061 * w,
                0.05562093689691305 * x - 0.20395524564742123 * y + 1.0571799111220335 * w)
    }

    /// The colour of a hue and tone, with as much of the chroma as the screen can show.
    static func solve(hue: Double, chroma: Double, tone: Double) -> (red: Double, green: Double, blue: Double) {
        let wanted = luminance(tone: tone)
        func at(_ chroma: Double) -> (Double, Double, Double) {
            var low = 0.0, high = 100.0
            for _ in 0..<32 {
                let j = (low + high) / 2, v = rgb(j, chroma, hue)
                if 0.2126 * v.0 + 0.7152 * v.1 + 0.0722 * v.2 < wanted { low = j } else { high = j }
            }
            return rgb((low + high) / 2, chroma, hue)
        }
        func shows(_ v: (Double, Double, Double)) -> Bool { [v.0, v.1, v.2].allSatisfy { $0 > -0.05 && $0 < 100.05 } }
        if tone <= 0 { return (0, 0, 0) }
        if tone >= 100 { return (1, 1, 1) }
        let grey = gamma(wanted)
        guard chroma > 0 else { return (grey, grey, grey) }
        var found = at(chroma)
        if !shows(found) {
            var low = 0.0, high = chroma
            for _ in 0..<20 {
                let mid = (low + high) / 2, v = at(mid)
                if shows(v) { low = mid; found = v } else { high = mid }
            }
            if low == 0 { return (grey, grey, grey) }
        }
        return (gamma(found.0), gamma(found.1), gamma(found.2))
    }
}
