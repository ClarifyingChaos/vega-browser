// Licensed under GPL-3.0. See LICENSE.
//
// A Chromium page's full screen: its view moves to a window of its own, as WebKit does with its pages, and back after.
// Chromium only says so (`fullscreen`); its own window is hidden (Chromium/main.mm, ToggleFullScreen).

import AppKit

@MainActor
final class ChromiumFullScreen: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private weak var place: NSView?  // Where the page was, in the tab or the preview.
    private let left: () -> Void
    private var leaving = false

    /// `left` runs once, when the window has let go of the page: by the page, Escape, the green button or the menu.
    init(_ view: NSView, left: @escaping () -> Void) {
        self.left = left
        let from = view.window.map { $0.convertToScreen(view.convert(view.bounds, to: nil)) } ?? NSScreen.main?.frame ?? .zero
        window = NSWindow(contentRect: from, styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        place = view.superview
        super.init()
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.collectionBehavior = .fullScreenPrimary
        window.delegate = self
        view.removeFromSuperview()
        view.translatesAutoresizingMaskIntoConstraints = true
        view.autoresizingMask = [.width, .height]
        view.frame = window.contentLayoutRect
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        window.toggleFullScreen(nil)
    }

    func leave() {
        guard !leaving else { return }
        leaving = true
        // Mid-way in, AppKit ignores this; windowDidEnterFullScreen asks again.
        if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
    }

    func windowDidEnterFullScreen(_ notification: Notification) { if leaving { window.toggleFullScreen(nil) } }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) { finish() }
    func windowWillExitFullScreen(_ notification: Notification) { leaving = true }
    func windowDidExitFullScreen(_ notification: Notification) { finish() }

    private func finish() {
        window.delegate = nil
        let view = window.contentView
        window.contentView = nil
        window.orderOut(nil)
        if let view, let place, place.window != nil {
            view.frame = place.bounds
            place.addSubview(view)
        }
        left()
    }
}
