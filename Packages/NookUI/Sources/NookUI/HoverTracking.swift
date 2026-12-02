// Licensed under GPL-3.0. See LICENSE.
// HoverTracking.swift
// NookUI
//
// Replaces SwiftUI's .onHover with NSTrackingArea-based hover detection.
// SwiftUI's .onHover causes expensive recursive view-tree hit-testing
// (MultiViewResponder.containsGlobalPoints) on every mouse move.
// NSTrackingArea delegates hover detection to AppKit, bypassing the traversal.

import SwiftUI
#if os(macOS)
import AppKit
#endif

#if os(macOS)

// MARK: - NSViewRepresentable

/// A tracking area follows the pointer's position whatever is drawn on top, so rows under a floating panel lit up
/// as the pointer crossed it. The panel says when it covers a window; only its own views, and those that ask, hover then.
@MainActor
public enum HoverCover {
    private static let windows = NSHashTable<NSWindow>.weakObjects()

    public static func set(_ covered: Bool, in window: NSWindow?) {
        guard let window else { return }
        if covered { windows.add(window) } else { windows.remove(window) }
        HoverResync.request(after: 0)
    }

    static func covers(_ window: NSWindow?) -> Bool { window.map { windows.contains($0) } ?? false }
}

public extension EnvironmentValues {
    /// Set on the covering panel: its hover keeps working.
    @Entry var nookAboveHoverCover: Bool = false
    /// Set in a pop-up that takes no keys: its rows hover although its window is not key.
    @Entry var nookHoverAlways: Bool = false
}

struct HoverTrackingView: NSViewRepresentable {
    var always = false
    var throughCover = false
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> HoverTrackingNSView {
        let view = HoverTrackingNSView()
        view.always = always || context.environment.nookHoverAlways
        view.ignoresCover = throughCover || context.environment.nookAboveHoverCover
        view.onHover = onHover
        return view
    }

    func updateNSView(_ nsView: HoverTrackingNSView, context: Context) {
        nsView.ignoresCover = throughCover || context.environment.nookAboveHoverCover
        nsView.onHover = onHover
    }
}

final class HoverTrackingNSView: NSView {
    var onHover: ((Bool) -> Void)?
    /// Tracks in a window that is not key, and while another app is in front.
    var always = false
    var ignoresCover = false
    private var trackingArea: NSTrackingArea?
    private var isHovered = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Kept: `.inVisibleRect` follows the view. Made anew on each pass of a moving layout, it sent exits with the
        // pointer still inside, and the hover blinked.
        if trackingArea == nil {
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, always ? .activeAlways : .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
        }
        // A relayout under a resting pointer may send nothing.
        resyncHover()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: HoverResync.notification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(resyncRequested), name: HoverResync.notification, object: nil)
            // No exit arrives while the window is not key, so the pointer may have left meanwhile.
            if !always {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(resyncRequested), name: NSWindow.didBecomeKeyNotification, object: window)
            }
        }
        resyncHover()
    }

    @objc private func resyncRequested() { resyncHover() }

    /// Derives hover from where the pointer actually is, for the cases no enter/exit arrives.
    private func resyncHover() {
        guard let window, always || window.isKeyWindow else {
            setHover(false, deferred: true)
            return
        }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        setHover(bounds.contains(point), deferred: true)
    }

    /// `deferred` keeps a resync out of the layout pass that triggered it; real enter and exit
    /// events stay synchronous so hover never lags a frame behind the pointer.
    private func setHover(_ value: Bool, deferred: Bool = false) {
        let value = value && (ignoresCover || !HoverCover.covers(window))
        guard value != isHovered else { return }
        isHovered = value
        guard deferred else {
            onHover?(value)
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isHovered == value else { return }
            self.onHover?(value)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        setHover(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHover(false)
    }
}

/// Rows that slide under a resting pointer get no enter event (`.inVisibleRect` areas move
/// without `updateTrackingAreas`), so a close asks every hover view to check the pointer again.
public enum HoverResync {
    static let notification = Notification.Name("NookHoverResync")

    @MainActor public static func request(after delay: TimeInterval) {
        // Once when the slide should be done, once more for a frame that landed late.
        for extra in [0, 0.1] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + extra) {
                NotificationCenter.default.post(name: notification, object: nil)
            }
        }
    }
}

// MARK: - View Modifier

struct HoverTrackingModifier: ViewModifier {
    var always = false
    var throughCover = false
    let onHover: (Bool) -> Void

    func body(content: Content) -> some View {
        content.background(
            HoverTrackingView(always: always, throughCover: throughCover, onHover: onHover)
        )
    }
}

#else

public enum HoverResync {
    @MainActor public static func request(after delay: TimeInterval) {}
}


/// Hover is a pointer notion; on iOS SwiftUI's own `.onHover` is cheap and only fires
/// with a connected pointer.
private struct HoverTrackingModifier: ViewModifier {
    var always = false
    var throughCover = false
    let onHover: (Bool) -> Void

    func body(content: Content) -> some View {
        content.onHover(perform: onHover)
    }
}

#endif

extension View {
    /// Drop-in replacement for `.onHover` that uses `NSTrackingArea` instead of
    /// SwiftUI's built-in hover hit-testing, avoiding expensive view-tree traversal.
    /// `always` keeps tracking while the window is not key, for controls used from another app.
    /// `throughCover` for a view that holds a floating panel up and must keep hearing the pointer under it.
    public func onHoverTracking(always: Bool = false, throughCover: Bool = false,
                                perform action: @escaping (Bool) -> Void) -> some View {
        modifier(HoverTrackingModifier(always: always, throughCover: throughCover, onHover: action))
    }
}
