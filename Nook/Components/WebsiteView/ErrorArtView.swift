// Licensed under GPL-3.0. See LICENSE.
//
//  ErrorArtView.swift
//  Nook
//
//  The animated pixel art of an error page: an SVG from the app bundle (scripts/gen-error-art.py), moving by its own
//  CSS, in the size that suits the screen. Its web view runs no script, loads nothing, keeps nothing and takes no clicks.
//

import SwiftUI
import WebKit

enum ErrorArt: String {
    case noAnswer = "error-no-answer", offline = "error-offline", notFound = "error-not-found"
    case certificate = "error-certificate", other = "error-other"

    /// Width over height of the artwork, and of its middle part shown on a page too narrow for all of it.
    static let aspect: CGFloat = 2000 / 667, croppedAspect: CGFloat = 1200 / 667

    /// Where that middle part starts, in the artwork's own width of 2000: on the sleeper, or the scene's middle.
    private var cropStart: Int { self == .noAnswer ? 0 : 400 }

    /// Which of the three sizes (scripts/gen-error-art.py) suits `pixels` screen pixels across the whole artwork.
    private static func size(pixels: CGFloat) -> String { pixels <= 800 ? "s" : (pixels <= 1334 ? "m" : "l") }

    /// The page that shows the picture, nil when the file is missing or unreadable.
    func html(width: CGFloat, screenScale: CGFloat, cropped: Bool) -> String? {
        let pixels = width * screenScale * (cropped ? 2000 / 1200 : 1)
        guard let file = Bundle.main.url(forResource: "\(rawValue)-\(Self.size(pixels: pixels))", withExtension: "svgz"),
              let packed = try? Data(contentsOf: file),
              let data = try? (packed as NSData).decompressed(using: .zlib) as Data,
              var svg = String(data: data, encoding: .utf8) else { return nil }
        if cropped {
            svg = svg.replacingOccurrences(of: "viewBox=\"0 0 2000 667\"", with: "viewBox=\"\(cropStart) 0 1200 667\"")
        }
        // Drawn larger than the artwork, its pixels stay square instead of blurring.
        let rendering = pixels > 2400 ? "svg image{image-rendering:pixelated}" : ""
        // The edges fade into the page, so the picture reads as part of it.
        return """
        <!doctype html><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">
        <style>html,body{margin:0;height:100%;overflow:hidden;background:#111}
        svg{display:block;width:100%;height:100%;
        -webkit-mask-image:linear-gradient(90deg,transparent,#000 3%,#000 97%,transparent),
        linear-gradient(transparent,#000 4%,#000 96%,transparent);-webkit-mask-composite:source-in}
        \(rendering)</style>\(svg)
        """
    }
}

struct ErrorArtView: NSViewRepresentable {
    let art: ErrorArt
    let cropped: Bool
    let width: CGFloat
    @Environment(\.displayScale) private var screenScale

    /// Takes no click, scroll or menu: it is a picture.
    final class PictureWebView: WKWebView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var acceptsFirstResponder: Bool { false }
    }

    final class Coordinator { var shown: String? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PictureWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = PictureWebView(frame: .zero, configuration: configuration)
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: PictureWebView, context: Context) {
        // A new page only when the picture changes, not on every point of a window resize.
        let key = "\(art.rawValue) \(cropped) \(Int(width * screenScale / 400))"
        guard context.coordinator.shown != key,
              let html = art.html(width: width, screenScale: screenScale, cropped: cropped) else { return }
        context.coordinator.shown = key
        view.loadHTMLString(html, baseURL: nil)
    }
}
