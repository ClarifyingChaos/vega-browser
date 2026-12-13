// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarPopup.swift
//  NookUI
//
//  FORK: the one pop-up of the sidebar: the space's colour, rounded corners and an arrow, starting at the sidebar's
//  edge so it never covers it. The system's popover can hang only from its button, and bends its arrow beside the
//  last button of a window. A window of its own, so a click in it never reaches what is under it.
//

#if os(macOS)
import AppKit
import SwiftUI
import NookDesign

public extension View {
    /// Opens `content` beside the sidebar from this view. `staysOpen` for one the pointer closes by leaving it and its
    /// button: a click elsewhere leaves it. `takesKeys` false for one that opens by itself, so what is being typed stays with the page.
    /// With no `arrow` it is a dropdown: under its button, or over it when there is no room below.
    func sidebarPopup<Content: View>(isPresented: Binding<Bool>, tint: Color, staysOpen: Bool = false,
                                     takesKeys: Bool = true, arrow: Bool = true,
                                     @ViewBuilder content: @escaping () -> Content) -> some View {
        modifier(SidebarPopupModifier(isPresented: isPresented, tint: tint, staysOpen: staysOpen,
                                      takesKeys: takesKeys && !staysOpen, arrow: arrow, popup: content))
    }

    /// Marks the sidebar, so a pop-up opened from inside it starts at its edge.
    func marksSidebarEdge() -> some View { background(SidebarMarker()) }
}

private struct SidebarPopupModifier<Popup: View>: ViewModifier {
    @Binding var isPresented: Bool
    let tint: Color
    let staysOpen: Bool
    let takesKeys: Bool
    let arrow: Bool
    @ViewBuilder let popup: () -> Popup
    /// Handed whole to the pop-up's window, which would otherwise start with none of it.
    @Environment(\.self) private var environment
    /// Where the button is in the window, as SwiftUI lays it out: its AppKit view is moved only after.
    @State private var button = CGRect.zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { button = $0 }
            .background(SidebarPopupAnchor(
            isPresented: $isPresented, button: button, tint: tint, staysOpen: staysOpen, takesKeys: takesKeys, arrow: arrow,
            content: isPresented ? AnyView(popup()
                .panelContent()
                .environment(\.self, environment)
                .environment(\.nookSidebarPalette, nil)
                .environment(\.nookAboveHoverCover, true)
                .environment(\.nookHoverAlways, staysOpen)
                .foregroundStyle(Color.primary)) : nil, dark: environment.colorScheme == .dark))
    }
}

extension NSEvent {
    /// Takes the release that follows a press already taken. A SwiftUI button fires on the release alone, and
    /// would open again what that press just closed.
    @MainActor static func swallowRelease() {
        var monitor: Any?
        monitor = addLocalMonitorForEvents(matching: [.leftMouseUp, .leftMouseDown, .leftMouseDragged]) { event in
            if event.type == .leftMouseDragged { return nil }
            monitor.map(removeMonitor)
            monitor = nil
            // A new press means the release went elsewhere: let it through.
            return event.type == .leftMouseUp ? nil : event
        }
    }
}

/// The pop-up's outline: a rounded box with an arrow on one side, `at` points along it from the top (or left).
/// A corner the arrow sits close to is tightened rather than the arrow bent.
struct SidebarPopupShape: Shape {
    var arrow: Edge
    var at: CGFloat
    static let depth: CGFloat = 11
    private static let half: CGFloat = 13
    private static let radius = NookDesign.Tab.panelRadius

    func path(in rect: CGRect) -> Path {
        // Drawn for an arrow on the left, then turned to the side asked for.
        let across = arrow == .top ? rect.height : rect.width
        let along = arrow == .top ? rect.width : rect.height
        let d = Self.depth, h = Self.half, big = Self.radius
        let y = min(max(at, h + 4), along - h - 4)
        let near = min(big, max(4, y - h)), far = min(big, max(4, along - y - h))
        var p = Path()
        p.move(to: CGPoint(x: d + near, y: 0))
        p.addLine(to: CGPoint(x: across - big, y: 0))
        p.addArc(tangent1End: CGPoint(x: across, y: 0), tangent2End: CGPoint(x: across, y: big), radius: big)
        p.addLine(to: CGPoint(x: across, y: along - big))
        p.addArc(tangent1End: CGPoint(x: across, y: along), tangent2End: CGPoint(x: across - big, y: along), radius: big)
        p.addLine(to: CGPoint(x: d + far, y: along))
        p.addArc(tangent1End: CGPoint(x: d, y: along), tangent2End: CGPoint(x: d, y: along - far), radius: far)
        p.addLine(to: CGPoint(x: d, y: y + h))
        p.addCurve(to: CGPoint(x: 0, y: y), control1: CGPoint(x: d, y: y + 6), control2: CGPoint(x: 0, y: y + 4))
        p.addCurve(to: CGPoint(x: d, y: y - h), control1: CGPoint(x: 0, y: y - 4), control2: CGPoint(x: d, y: y - 6))
        p.addLine(to: CGPoint(x: d, y: near))
        p.addArc(tangent1End: CGPoint(x: d, y: 0), tangent2End: CGPoint(x: d + near, y: 0), radius: near)
        p.closeSubpath()
        switch arrow {
        case .leading: return p
        case .trailing: return p.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.width, ty: 0))
        default: return p.applying(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0))
        }
    }
}

private final class SidebarMarkerView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct SidebarMarker: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { SidebarMarkerView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

private struct SidebarPopupAnchor: NSViewRepresentable {
    @Binding var isPresented: Bool
    let button: CGRect
    let tint: Color
    let staysOpen: Bool
    let takesKeys: Bool
    let arrow: Bool
    let content: AnyView?
    let dark: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { SidebarMarkerFreeView() }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        let binding = $isPresented
        coordinator.close = { binding.wrappedValue = false }
        coordinator.button = button
        coordinator.arrowed = arrow
        coordinator.dark = dark
        // After this pass: a window is not opened or resized in the middle of a layout.
        DispatchQueue.main.async { [weak view] in
            guard let content, let view, view.window != nil else { return coordinator.dismiss() }
            // Its button went in the same pass: showing now would leave a pop-up nothing closes.
            guard !coordinator.isGone, !coordinator.button.isEmpty else { return }
            coordinator.show(content, from: view, tint: tint, staysOpen: staysOpen, takesKeys: takesKeys)
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.isGone = true
        coordinator.dismiss()
    }

    private final class SidebarMarkerFreeView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    @MainActor
    final class Coordinator {
        var close: () -> Void = {}
        var isGone = false
        var button = CGRect.zero
        var arrowed = true
        var dark = true
        private var panel: Panel?
        private var host: NSHostingView<AnyView>?
        private weak var anchor: NSView?
        private var monitors: [Any] = []
        private var observers: [NSObjectProtocol] = []
        private var size = CGSize.zero
        private var tint = Color.gray
        private var content = AnyView(EmptyView())

        func show(_ content: AnyView, from anchor: NSView, tint: Color, staysOpen: Bool, takesKeys: Bool) {
            self.anchor = anchor
            self.tint = tint
            let content = AnyView(content.vegaText())
            self.content = content
            if let host {
                host.rootView = framed()
                place()
                return
            }
            guard let window = anchor.window else { return }
            let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            // A click on one that takes no keys must not take them either.
            panel.becomesKeyOnlyIfNeeded = !takesKeys
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isReleasedWhenClosed = false
            // Vega's own fade, quicker out than in.
            panel.animationBehavior = .none
            panel.alphaValue = 0
            panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            self.panel = panel
            // Measured before it is placed.
            size = NSHostingView(rootView: content.fixedSize()).fittingSize
            let host = NSHostingView(rootView: framed())
            host.sizingOptions = []
            self.host = host
            panel.contentView = host
            place()
            window.addChildWindow(panel, ordered: .above)
            if takesKeys { panel.makeKeyAndOrderFront(nil) } else { panel.orderFront(nil) }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NookDesign.Motion.popInDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
            watch(window, staysOpen: staysOpen)
        }

        func dismiss() {
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let panel else { return }
            self.panel = nil
            host = nil
            let wasKey = panel.isKeyWindow
            let parent = panel.parent
            if wasKey { parent?.makeKey() }
            panel.ignoresMouseEvents = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NookDesign.Motion.popOutDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            } completionHandler: {
                parent?.removeChildWindow(panel)
                panel.orderOut(nil)
            }
        }

        /// Where the arrow is, and which side of the pop-up it is on.
        private var placement = (arrow: Edge.leading, at: CGFloat(0), origin: CGPoint.zero)
        private var pointed = true

        private func place() {
            guard let window = anchor?.window, let content = window.contentView, let panel else { return }
            let button = window.convertToScreen(CGRect(x: self.button.minX, y: content.bounds.height - self.button.maxY,
                                                       width: self.button.width, height: self.button.height))
            let bounds = window.frame.insetBy(dx: 4, dy: 4)
            let depth = SidebarPopupShape.depth
            let middle = CGPoint(x: button.midX, y: button.midY)
            // A button in the title row has no room for the arrow beside it, so its pop-up opens below.
            let sidebar = bounds.maxY - middle.y < 24 ? nil : Self.markers(in: window.contentView)
                .map { window.convertToScreen($0.convert($0.bounds, to: nil)) }
                .first { $0.contains(middle) }
            // One that would hang out of the window under its button opens as a dropdown does, over it instead.
            let hangs = sidebar == nil && button.minY - size.height - depth < bounds.minY
                && button.maxY + 4 + size.height <= bounds.maxY
            pointed = arrowed && !hangs
            if !pointed {
                let x = max(bounds.minX, min(bounds.maxX - size.width, button.maxX - size.width))
                let below = button.minY - 4 - size.height
                let y = below >= bounds.minY ? below : max(bounds.minY, min(button.maxY + 4, bounds.maxY - size.height))
                placement = (.top, 0, CGPoint(x: x, y: y))
                panel.setFrame(CGRect(origin: placement.origin, size: size), display: true)
            } else if let sidebar {
                let onRight = sidebar.midX > window.frame.midX
                let total = CGSize(width: size.width + depth, height: size.height)
                // Level with the button, held inside the window.
                // A pop-up taller than the window hangs below it, never above.
                let y = min(max(bounds.minY, middle.y - total.height / 2), bounds.maxY - total.height)
                let x = onRight ? sidebar.minX - total.width : sidebar.maxX
                placement = (onRight ? .trailing : .leading, y + total.height - middle.y, CGPoint(x: x, y: y))
                panel.setFrame(CGRect(origin: placement.origin, size: total), display: true)
            } else {
                // A button in the title row or outside the sidebar (the address bar above the page, or the sidebar hidden): below it.
                let total = CGSize(width: size.width, height: size.height + depth)
                let x = max(bounds.minX, min(bounds.maxX - total.width, middle.x - total.width / 2))
                let y = button.minY - total.height
                placement = (.top, middle.x - x, CGPoint(x: x, y: y))
                panel.setFrame(CGRect(origin: placement.origin, size: total), display: true)
            }
            host?.rootView = framed()
            panel.invalidateShadow()
        }

        private func framed() -> AnyView {
            let shape = pointed ? AnyShape(SidebarPopupShape(arrow: placement.arrow, at: placement.at))
                : AnyShape(NookDesign.Radius.shape(NookDesign.Tab.panelRadius))
            let depth = pointed ? SidebarPopupShape.depth : 0
            let inset = EdgeInsets(top: placement.arrow == .top ? depth : 0, leading: placement.arrow == .leading ? depth : 0,
                                   bottom: 0, trailing: placement.arrow == .trailing ? depth : 0)
            return AnyView(content
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] new in self?.resize(to: new) }
                .padding(inset)
                .background(shape.fill(tint))
                .overlay(shape.stroke(Color.primary.opacity(0.14), lineWidth: 0.75))
                .clipShape(shape)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .ignoresSafeArea())
        }

        private func resize(to new: CGSize) {
            guard new.width > 1, abs(new.width - size.width) > 0.5 || abs(new.height - size.height) > 0.5 else { return }
            size = new
            DispatchQueue.main.async { [weak self] in self?.place() }
        }

        private static func markers(in view: NSView?) -> [NSView] {
            guard let view, !view.isHidden else { return [] }
            return (view is SidebarMarkerView ? [view] : []) + view.subviews.flatMap { markers(in: $0) }
        }

        private func watch(_ window: NSWindow, staysOpen: Bool) {
            let center = NotificationCenter.default
            for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
                observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.place() }
                })
            }
            // One that stays open still closes on Escape; the pointer decides the rest.
            let events: NSEvent.EventTypeMask = staysOpen ? .keyDown : [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
            if let monitor = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) ?? event }
            }) { monitors.append(monitor) }
            guard !staysOpen else { return followPointer() }
            observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            })
        }

        /// Asks where the pointer is rather than waiting for hover events, which a window that is not key is never sent.
        /// One opened from the keyboard waits for the pointer to come first. A held button keeps it, as something is
        /// being dragged out, and so does a menu opened from it.
        private func followPointer() {
            Task { @MainActor [weak self] in
                var came = false, away = 0
                while let panel = self?.panel {
                    if self?.holdsPointer(panel) == true { came = true; away = 0 }
                    else if came, NSEvent.pressedMouseButtons == 0, !VegaAppKitMenu.isOpen { away += 1 }
                    if away == 4 { self?.close(); return }
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }

        /// The pop-up, its button, and the strip between them.
        private func holdsPointer(_ panel: NSPanel) -> Bool {
            guard let window = anchor?.window, let content = window.contentView else { return false }
            let button = window.convertToScreen(CGRect(x: self.button.minX, y: content.bounds.height - self.button.maxY,
                                                       width: self.button.width, height: self.button.height))
            let strip = CGRect(x: min(button.minX, panel.frame.maxX), y: button.minY,
                               width: max(button.maxX, panel.frame.minX) - min(button.minX, panel.frame.maxX), height: button.height)
            let mouse = NSEvent.mouseLocation
            return panel.frame.contains(mouse) || strip.contains(mouse)
        }

        /// Escape and a click elsewhere close it. The click goes on to what it landed on, except on the button that
        /// opened this, which would only open it again.
        private func handle(_ event: NSEvent) -> NSEvent? {
            guard let panel else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53, event.window === panel || event.window === anchor?.window else { return event }
                close()
                // From the page, Escape is the page's too.
                return event.window === panel ? nil : event
            }
            // Its own windows (a menu's, a dialog's, a popover opened from it) are part of it.
            var window = event.window
            while let current = window {
                if current === panel { return event }
                window = current.sheetParent ?? current.parent
                if current === anchor?.window { break }
            }
            if let content = anchor?.window?.contentView, event.window === anchor?.window,
               button.contains(CGPoint(x: event.locationInWindow.x, y: content.bounds.height - event.locationInWindow.y)) {
                close()
                // The release too: a SwiftUI button fires on it alone and would open the pop-up again.
                NSEvent.swallowRelease()
                return nil
            }
            close()
            return event
        }

        private final class Panel: NSPanel {
            override var canBecomeKey: Bool { true }
        }
    }
}
#endif
