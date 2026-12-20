// Licensed under GPL-3.0. See LICENSE.
import AppKit
import SwiftUI
import NookDesign
import NookWeb
import NookUI
import NookSettings

/// Native cursor ownership keeps the resize cursor stable over the sidebar edge.
struct SidebarResizeView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var settings
    @Environment(\.nookUsesDefaultSpaceTheme) private var usesDefaultTheme
    @Environment(\.colorScheme) private var colorScheme
    @State private var startingWidth: CGFloat = 0
    @State private var drag = SidebarDrag(startingWidth: 0)
    @State private var didHide = false
    @State private var sessionID = UUID().uuidString

    private var indicatorColor: NSColor {
        if usesDefaultTheme {
            return NSColor(colorScheme == .dark
                ? NookDesign.SidebarChrome.defaultResizeDark
                : NookDesign.SidebarChrome.defaultResizeLight)
        }
        return NSColor(browserManager.accentColor).withAlphaComponent(0.8)
    }

    var body: some View {
        SidebarResizeHandle(
            color: indicatorColor,
            sidebarOnLeft: settings.sidebarPosition != .right,
            onHover: { windowState.isSidebarResizeHovered = $0 },
            onStart: {
                guard windowState.isSidebarVisible,
                      DragLockManager.shared.startDrag(ownerID: sessionID) else { return false }
                startingWidth = windowState.shownSidebarWidth(settings)
                drag = SidebarDrag(startingWidth: startingWidth)
                didHide = false
                return true
            },
            onDrag: { delta, velocity in
                guard !didHide else { return }
                let direction: CGFloat = settings.sidebarPosition == .right ? -1 : 1
                let raw = startingWidth + delta * direction
                // Dragged narrow, the sidebar becomes the icon sidebar; dragged wide again, the full one.
                if raw >= SidebarWidth.hideRail, raw < SidebarWidth.toRail {
                    if !settings.sidebarIconsOnly { withAnimation(NookDesign.Motion.fastSpatial) { settings.sidebarIconsOnly = true } }
                    return
                }
                if raw >= SidebarWidth.toRail, settings.sidebarIconsOnly {
                    withAnimation(NookDesign.Motion.fastSpatial) { settings.sidebarIconsOnly = false }
                }
                let step = drag.update(
                    raw: raw,
                    velocity: velocity * direction,
                    now: ProcessInfo.processInfo.systemUptime
                )
                if step.haptic { Haptics.alignment() }
                if step.width == 0 {
                    // Dragged shut: keep the old width for the next time it opens. The handle goes
                    // away before mouseUp, so release the drag here.
                    didHide = true
                    DragLockManager.shared.endDrag(ownerID: sessionID)
                    windowState.isSidebarResizeHovered = false
                    browserManager.updateSidebarWidth(
                        min(max(startingWidth, SidebarWidth.min), SidebarWidth.max), for: windowState)
                    browserManager.saveSidebarWidthToDefaults()
                    browserManager.toggleSidebar(for: windowState)
                    return
                }
                guard step.width != windowState.sidebarWidth else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    // Do not broadcast BrowserManager.objectWillChange on every mouse event.
                    windowState.sidebarWidth = step.width
                    windowState.sidebarContentWidth = max(step.width - 16, 0)
                }
            },
            onEnd: {
                if !didHide {
                    // A drag past a limit gave a little; it settles back to the limit.
                    let settled = min(max(windowState.sidebarWidth, SidebarWidth.min), SidebarWidth.max)
                    if settled != windowState.sidebarWidth, !settings.sidebarIconsOnly {
                        withAnimation(NookDesign.Motion.fastSpatial) {
                            windowState.sidebarWidth = settled
                            windowState.sidebarContentWidth = max(settled - 16, 0)
                        }
                    }
                    browserManager.updateSidebarWidth(windowState.sidebarWidth, for: windowState)
                    browserManager.saveSidebarWidthToDefaults()
                }
                DragLockManager.shared.endDrag(ownerID: sessionID)
            },
            onReset: {
                browserManager.updateSidebarWidth(SidebarWidth.standard, for: windowState)
                browserManager.saveSidebarWidthToDefaults()
            }
        )
        // FORK: the handle spans the 8 pt gap between sidebar and page plus 4 pt of the sidebar.
        // It sat only inside the sidebar, so a press on the visible gap landed on the window
        // background's drag surface and moved the whole window instead of resizing.
        .frame(width: 12)
        .offset(x: settings.sidebarPosition == .right ? -8 : 8)
        .onDisappear {
            windowState.isSidebarResizeHovered = false
            DragLockManager.shared.endDrag(ownerID: sessionID)
        }
    }
}

struct SidebarResizeHandle: NSViewRepresentable {
    var color: NSColor
    var sidebarOnLeft: Bool
    var onHover: (Bool) -> Void
    var onStart: () -> Bool
    var onDrag: (CGFloat, CGFloat) -> Void
    var onEnd: () -> Void
    var onReset: () -> Void

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {
        view.callbacks = self
        view.isRightOfSidebar = sidebarOnLeft
        view.updateIndicator()
    }

    final class Handle: NSView {
        var callbacks: SidebarResizeHandle?
        /// The handle's gap half is on its trailing side when the sidebar is on the left.
        var isRightOfSidebar = true
        private var tracking: NSTrackingArea?
        private var hovered = false
        private var dragging = false
        private var startX: CGFloat = 0
        private var velocity = DragVelocity(startTime: 0)
        private var waitsForPointerMovement = false
        private var pendingAppearance: DispatchWorkItem?
        private let indicator = CALayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            indicator.cornerRadius = 2
            indicator.opacity = 0
            layer?.addSublayer(indicator)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layout() {
            super.layout()
            updateIndicator()
        }

        func updateIndicator() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // A 4 pt line in the middle of the gap, whatever the handle's hit width.
            let gapMid = bounds.midX + (bounds.width / 2 - 4) * (isRightOfSidebar ? 1 : -1)
            // The handle runs the full height so no part of the gap drags the window; only the line is inset.
            indicator.frame = NSRect(x: gapMid - 2, y: bounds.minY + 10, width: 4, height: max(bounds.height - 20, 0))
            indicator.backgroundColor = callbacks?.color.cgColor
            CATransaction.commit()
        }

        override var mouseDownCanMoveWindow: Bool { false }

        /// The window this handle made still, to give back. In the title band macOS moves the window on a press
        /// before any view sees it, so the window is still while the pointer is on the handle.
        private weak var heldWindow: NSWindow?
        /// With Vega in the background the handle gets no hover events, so it watches the pointer's moves itself.
        private var pointerWatch: [Any] = []

        private func holdWindow(_ hold: Bool) {
            if hold, let window, window.isMovable, heldWindow == nil {
                window.isMovable = false
                heldWindow = window
            } else if !hold, let held = heldWindow {
                held.isMovable = true
                heldWindow = nil
            }
        }

        private func pointerOnHandle() -> Bool {
            guard let window else { return false }
            let point = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            return bounds.intersection(visibleRect).contains(point)
        }

        private func containsPointer(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, window.isKeyWindow else { return false }
            return bounds.intersection(visibleRect).contains(convert(event.locationInWindow, from: nil))
        }

        private func setHovered(_ inside: Bool) {
            guard inside != hovered else { return }
            hovered = inside
            holdWindow(inside || dragging)
            callbacks?.onHover(inside || dragging)
            (inside || dragging ? NSCursor.resizeLeftRight : NSCursor.arrow).set()
            pendingAppearance?.cancel()
            pendingAppearance = nil
            if dragging {
                setIndicatorVisible(true, duration: 0)
            } else if inside {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.hovered, !self.dragging else { return }
                    self.setIndicatorVisible(true, duration: 0.20)
                }
                pendingAppearance = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20, execute: work)
            } else {
                setIndicatorVisible(false, duration: 0.18)
            }
        }

        private func setIndicatorVisible(_ visible: Bool, duration: CFTimeInterval) {
            let target: Float = visible ? 1 : 0
            let current = indicator.presentation()?.opacity ?? indicator.opacity
            indicator.removeAnimation(forKey: "hoverFade")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            indicator.opacity = target
            CATransaction.commit()
            if duration > 0, current != target {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = current
                fade.toValue = target
                fade.duration = duration
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                indicator.add(fade, forKey: "hoverFade")
            }
        }

        deinit {
            pendingAppearance?.cancel()
            pointerWatch.forEach(NSEvent.removeMonitor)
        }

        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect, .enabledDuringMouseDrag], owner: self, userInfo: nil)
            addTrackingArea(area)
            tracking = area
        }
        override func cursorUpdate(with event: NSEvent) {
            if dragging || containsPointer(event) { NSCursor.resizeLeftRight.set() }
        }
        override func mouseEntered(with event: NSEvent) {
            guard !dragging, !waitsForPointerMovement else { return }
            setHovered(containsPointer(event))
        }
        override func mouseExited(with event: NSEvent) {
            holdWindow(dragging) // also a hold from the background, never hovered here
            setHovered(false)
            if !dragging { NSCursor.arrow.set() }
        }
        // The handle goes away mid-drag (dragged shut or to the icon sidebar) and gets no exit or mouseUp.
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil, hovered || dragging { NSCursor.arrow.set() }
            holdWindow(false)
            pointerWatch.forEach(NSEvent.removeMonitor)
            pointerWatch = []
            guard newWindow != nil else { return }
            let follow = { [weak self] in
                guard let self, !self.dragging, NSApp.isActive == false else { return }
                self.holdWindow(self.pointerOnHandle())
            }
            pointerWatch = [
                NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in follow() },
                NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { follow(); return $0 },
            ].compactMap { $0 }
        }
        override func mouseMoved(with event: NSEvent) {
            guard !dragging else { return }
            waitsForPointerMovement = false
            setHovered(containsPointer(event))
        }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { callbacks?.onReset(); return }
            dragging = callbacks?.onStart() ?? false
            startX = NSEvent.mouseLocation.x
            velocity = DragVelocity(startTime: event.timestamp)
            if dragging {
                pendingAppearance?.cancel()
                pendingAppearance = nil
                callbacks?.onHover(true)
                setIndicatorVisible(true, duration: 0)
            }
            updateIndicator()
        }
        override func mouseDragged(with event: NSEvent) {
            guard dragging else { return }
            NSCursor.resizeLeftRight.set()
            let x = NSEvent.mouseLocation.x
            let speed = velocity.add(dx: event.deltaX, time: event.timestamp)
            callbacks?.onDrag(x - startX, speed)
        }
        override func mouseUp(with event: NSEvent) {
            guard dragging else { return }
            dragging = false
            waitsForPointerMovement = true
            hovered = false
            holdWindow(false)
            pendingAppearance?.cancel()
            pendingAppearance = nil
            callbacks?.onHover(false)
            NSCursor.arrow.set()
            setIndicatorVisible(false, duration: 0.18)
            updateIndicator()
            callbacks?.onEnd()
            // Layout and tracking-area updates cannot re-show the handle after release.
            // Only a subsequent physical mouse movement may activate hover again.
        }

    }
}
