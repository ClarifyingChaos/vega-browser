// Licensed under GPL-3.0. See LICENSE.
//
//  FilmGrain.swift
//  NookUI
//
//  Film grain for a portrait capture: made once with Core Image as black and white specks of varying alpha, so tiling it over
//  a color adds texture without graying the color, and drawn one texture pixel to one screen pixel.
//

import CoreImage
import Foundation
import SwiftUI

public struct FilmGrain: View {
    let opacity: Double
    @Environment(\.displayScale) private var displayScale
    @State private var tile: CGImage?

    public init(opacity: Double) { self.opacity = opacity }

    public var body: some View {
        // A stack, not a Group: the task has to run while there is no texture to show.
        ZStack {
            if let tile = tile ?? Self.cache.tile {
                Image(decorative: tile, scale: displayScale)
                    .resizable(resizingMode: .tile)
                    .blendMode(.softLight)
                    .opacity(opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task { tile = await Self.cache.load() }
    }

    /// The texture is made off the main thread, once; nothing draws until it is ready.
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var made: CGImage?

        var tile: CGImage? { lock.withLock { made } }

        func load() async -> CGImage? {
            if let tile { return tile }
            let new = await Task.detached(priority: .utility) { FilmGrain.make() }.value
            if let new { lock.withLock { made = new } }
            return new
        }
    }

    private static let cache = Cache()

    nonisolated private static func make() -> CGImage? {
        guard let infinite = CIFilter(name: "CIRandomGenerator")?.outputImage else { return nil }
        let size = 256
        // One tile of noise repeated forever: a blur of it is periodic, so the cropped center tiles seamlessly.
        // A little blur, so a speck is softer than a pixel.
        let gray = infinite.cropped(to: CGRect(x: 0, y: 0, width: size, height: size)).applyingFilter("CIAffineTile")
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 0.6])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.8])
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        let rowBytes = size * 4
        var pixels = [UInt8](repeating: 0, count: rowBytes * size)
        CIContext(options: [.useSoftwareRenderer: false]).render(
            gray.cropped(to: rect).settingAlphaOne(in: rect), toBitmap: &pixels, rowBytes: rowBytes, bounds: rect,
            format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        // Above middle gray becomes white, below black, with alpha growing away from the middle.
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let g = Double(pixels[i]) / 255
            let alpha = min(1, abs(g - 0.5) * 2)
            let value = g > 0.5 ? alpha : 0
            pixels[i] = UInt8(value * 255); pixels[i + 1] = pixels[i]; pixels[i + 2] = pixels[i]
            pixels[i + 3] = UInt8(alpha * 255)
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)
        return provider.flatMap {
            CGImage(
                width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}
