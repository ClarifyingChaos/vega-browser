// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionPopupLook.swift
//  Nook
//
//  An extension's pop-up in Vega's shape: WebKit's popover keeps opening and closing it, Vega draws the frame,
//  arrow and corners over the system's material.
//

import AppKit
import SwiftUI
import WebKit
import NookDesign
import NookUI
import NookWeb

@MainActor
enum ExtensionPopupLook {
    /// Dresses a popover already on screen. `anchor` is its button, on screen.
    static func apply(to popover: NSPopover, webView: NSView, anchor: CGRect, fill: Color) {
        guard let frame = webView.superview, let window = frame.window else { return }
        frame.subviews.compactMap { $0 as? Backing }.forEach { $0.removeFromSuperview() }
        // The system's glass sits beside the web view in the popover's frame.
        for view in frame.subviews where view !== webView { view.isHidden = true }
        let backing = Backing(popover: popover, webView: webView, anchor: anchor, fill: NSColor(fill))
        backing.frame = frame.bounds
        backing.autoresizingMask = [.width, .height]
        frame.addSubview(backing, positioned: .below, relativeTo: webView)
        webView.wantsLayer = true
        webView.layer?.cornerRadius = NookDesign.Tab.radius
        webView.layer?.cornerCurve = .continuous
        webView.layer?.masksToBounds = true
        if let webView = webView as? WKWebView { dress(webView) }
        DispatchQueue.main.async { [weak backing] in backing?.pad() }
        window.invalidateShadow()
    }

    /// A page that sets no background of its own gets Vega's dark shade, with light text unless it chose its
    /// own; one that set only dark text keeps it, on white. Run again after a reload.
    static func dress(_ webView: WKWebView) {
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .defaultClient) { [weak webView] result in
            if case .success(let value) = result, value as? Bool == true { webView?.setDrawsPageBackground(false) }
        }
    }

    static let script = """
    const root = document.documentElement, body = document.body || root;
    const clear = e => { const s = getComputedStyle(e); return s.backgroundImage === 'none' && /rgba\\(.*, 0\\)$|^transparent$/.test(s.backgroundColor); };
    if (!clear(root) || !clear(body)) return false;
    const [r, g, b] = getComputedStyle(body).color.match(/[\\d.]+/g).map(Number);
    const dark = 0.2126 * r + 0.7152 * g + 0.0722 * b < 110;
    if (dark && r + g + b > 0) { root.style.backgroundColor = '#fff'; return false; }
    root.style.colorScheme = 'dark';
    if (dark) body.style.color = '#ececef';
    return true;
    """

    private final class Backing: NSView {
        private weak var webView: NSView?
        private let anchor: CGRect
        private let fill: NSColor
        private let panel = CAShapeLayer(), well = CAShapeLayer()
        private weak var popover: NSPopover?
        /// The popover's size as last padded, and the watch on it: WebKit sets the page's own size as the page changes.
        private var padded = CGSize.zero
        private var sizing: NSKeyValueObservation?
        /// shortcut: a page whose size follows its view would grow with every padding, so padding stops after a few.
        private var rounds = 0
        /// Between the page and the panel's edge.
        private static let padding: CGFloat = 6

        init(popover: NSPopover, webView: NSView, anchor: CGRect, fill: NSColor) {
            self.popover = popover
            self.webView = webView
            self.anchor = anchor
            self.fill = fill
            super.init(frame: .zero)
            wantsLayer = true
            layer?.addSublayer(panel)
            layer?.addSublayer(well)
            sizing = popover.observe(\.contentSize) { [weak self] _, _ in
                // After this pass: a popover resized in the middle of a layout never settles, and AppKit raises.
                DispatchQueue.main.async { self?.pad() }
            }
        }

        /// Grows the popover round the page's own size, so the page keeps that size inside the padding.
        func pad() {
            guard let popover, let webView, let frame = webView.superview, popover.contentSize != padded, rounds < 12 else { return }
            if webView is WKWebView { rounds += 1 }  // A Chromium page's size is its content's own.
            let page = popover.contentSize
            padded = CGSize(width: page.width + 2 * Self.padding, height: page.height + 2 * Self.padding)
            popover.contentSize = padded
            // The popover's frame is its content with the arrow's margin all round.
            let margin = (frame.bounds.width - padded.width) / 2 + Self.padding
            webView.frame = frame.bounds.insetBy(dx: margin, dy: margin)
            needsLayout = true
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            draw()
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            needsLayout = true
        }

        private func draw() {
            guard let webView, let window, bounds.width > 0 else { return }
            let page = webView.frame
            let body = page.insetBy(dx: -Self.padding, dy: -Self.padding)
            let radius = min(NookDesign.Tab.panelRadius, body.height / 2)
            var outline = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
            // The arrow points back at the button, from the side of the panel that faces it.
            let target = convert(window.convertPoint(fromScreen: CGPoint(x: anchor.midX, y: anchor.midY)), from: nil)
            let x = min(max(target.x, body.minX + radius), body.maxX - radius)
            let y = min(max(target.y, body.minY + radius), body.maxY - radius)
            let tip: CGPoint, along: CGVector
            if target.y > body.maxY { tip = CGPoint(x: x, y: bounds.maxY); along = CGVector(dx: 11, dy: 0) }
            else if target.y < body.minY { tip = CGPoint(x: x, y: bounds.minY); along = CGVector(dx: 11, dy: 0) }
            else if target.x < body.minX { tip = CGPoint(x: bounds.minX, y: y); along = CGVector(dx: 0, dy: 11) }
            else { tip = CGPoint(x: bounds.maxX, y: y); along = CGVector(dx: 0, dy: 11) }
            // Its base sits a point inside the panel, so the two outlines join into one.
            let base = CGPoint(x: min(max(tip.x, body.minX + 1), body.maxX - 1), y: min(max(tip.y, body.minY + 1), body.maxY - 1))
            let arrow = CGMutablePath()
            arrow.addLines(between: [CGPoint(x: base.x - along.dx, y: base.y - along.dy), tip,
                                     CGPoint(x: base.x + along.dx, y: base.y + along.dy)])
            arrow.closeSubpath()
            outline = outline.union(arrow)
            panel.path = outline
            panel.fillColor = fill.cgColor
            panel.strokeColor = NSColor.white.withAlphaComponent(0.14).cgColor
            panel.lineWidth = 0.75
            well.path = CGPath(roundedRect: page, cornerWidth: NookDesign.Tab.radius, cornerHeight: NookDesign.Tab.radius, transform: nil)
            // The panel's colour, a shade deeper.
            well.fillColor = (fill.blended(withFraction: 0.3, of: .black) ?? fill).cgColor
            window.invalidateShadow()
        }
    }
}
