// Licensed under GPL-3.0. See LICENSE.
import AppKit

/// The window's edges and corners: the resize cursor, and the resize itself. The page, the sidebar and the title
/// band all set their own cursors right up to the border and covered AppKit's, and a press there went to the
/// window-drag surface, so the band showed the resize cursor but moved the window. This view sits above them and
/// takes presses only inside the band.
@MainActor
final class WindowEdgeCursorView: NSView {
    private static let band: CGFloat = 5
    /// Whether the last cursor set here was a resize one, so leaving the band puts the arrow back once.
    private var showsResize = false

    static func install(in window: NSWindow) {
        guard let frameView = window.contentView?.superview,
              !frameView.subviews.contains(where: { $0 is WindowEdgeCursorView }) else { return }
        let view = WindowEdgeCursorView(frame: frameView.bounds)
        view.autoresizingMask = [.width, .height]
        frameView.addSubview(view, positioned: .above, relativeTo: nil)
    }

    private var resizable: Bool {
        guard let window else { return false }
        return window.styleMask.contains(.resizable) && !window.styleMask.contains(.fullScreen)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        resizable && Self.edges(at: convert(point, from: superview), in: bounds) != nil ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { update(for: event) }
    override func mouseEntered(with event: NSEvent) { update(for: event) }
    override func mouseExited(with event: NSEvent) { leaveBand() }
    override func cursorUpdate(with event: NSEvent) { update(for: event) }

    private func update(for event: NSEvent) {
        guard resizable, let cursor = Self.cursor(at: convert(event.locationInWindow, from: nil), in: bounds) else {
            return leaveBand()
        }
        cursor.set()
        showsResize = true
    }

    /// The views inside set their own cursor on their next move; until then the arrow, not a stale resize cursor.
    private func leaveBand() {
        guard showsResize else { return }
        showsResize = false
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, let edges = Self.edges(at: convert(event.locationInWindow, from: nil), in: bounds) else { return }
        let start = NSEvent.mouseLocation
        let original = window.frame
        let minSize = window.minSize
        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: NSEvent.foreverDuration,
                           mode: .eventTracking) { event, stop in
            guard let event, event.type == .leftMouseDragged else { stop.pointee = true; return }
            let mouse = NSEvent.mouseLocation
            window.setFrame(Self.resized(original, edges: edges, dx: mouse.x - start.x, dy: mouse.y - start.y, minSize: minSize),
                            display: true)
        }
    }

    struct Edges: Equatable { var left = false, right = false, top = false, bottom = false }

    /// The edges a point in the band is on, nil in the middle.
    static func edges(at point: NSPoint, in bounds: NSRect) -> Edges? {
        let edges = Edges(left: point.x <= band, right: point.x >= bounds.width - band,
                          top: point.y >= bounds.height - band, bottom: point.y <= band)
        return edges == Edges() ? nil : edges
    }

    /// The frame after a drag of the given edges, the opposite sides staying put and the size kept above the minimum.
    static func resized(_ frame: NSRect, edges: Edges, dx: CGFloat, dy: CGFloat, minSize: NSSize) -> NSRect {
        var result = frame
        if edges.right { result.size.width = max(frame.width + dx, minSize.width) }
        if edges.left {
            result.size.width = max(frame.width - dx, minSize.width)
            result.origin.x = frame.maxX - result.width
        }
        if edges.top { result.size.height = max(frame.height + dy, minSize.height) }
        if edges.bottom {
            result.size.height = max(frame.height - dy, minSize.height)
            result.origin.y = frame.maxY - result.height
        }
        return result
    }

    /// The resize cursor for a point in the band along an edge, nil in the middle.
    static func cursor(at point: NSPoint, in bounds: NSRect) -> NSCursor? {
        guard let e = edges(at: point, in: bounds) else { return nil }
        let position: NSCursor.FrameResizePosition
        switch (e.left, e.right, e.top, e.bottom) {
        case (true, _, true, _): position = .topLeft
        case (_, true, true, _): position = .topRight
        case (true, _, _, true): position = .bottomLeft
        case (_, true, _, true): position = .bottomRight
        case (true, _, _, _): position = .left
        case (_, true, _, _): position = .right
        case (_, _, true, _): position = .top
        default: position = .bottom
        }
        return NSCursor.frameResize(position: position, directions: .all)
    }
}
