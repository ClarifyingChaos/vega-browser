// Licensed under GPL-3.0. See LICENSE.
//
//  VegaTooltip.swift
//  NookDesign
//
//  Vega's hover label, in place of the system's: shown after the pointer rests, gone when it leaves or presses.
//  VoiceOver reads the same words as the control's hint.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

public extension View {
    /// `help(_:)` in Vega's shape. `atOnce` for a control with no name of its own: almost no wait, centred over it.
    @ViewBuilder
    func vegaHelp(_ text: String, atOnce: Bool = false) -> some View {
        #if os(macOS)
        modifier(VegaTooltipModifier(text: text, atOnce: atOnce))
        #else
        help(text)
        #endif
    }
}

#if os(macOS)
private struct VegaTooltipModifier: ViewModifier {
    let text: String
    let atOnce: Bool
    @State private var id = UUID()
    @State private var frame = CGRect.zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onHover { inside in
                if inside, !text.isEmpty { VegaTooltip.shared.rest(on: id, text: text, over: atOnce ? frame : nil) } else { VegaTooltip.shared.leave(id) }
            }
            .onChange(of: text) { VegaTooltip.shared.leave(id) }
            .onDisappear { VegaTooltip.shared.leave(id) }
            .accessibilityHint(Text(text))
    }
}

/// The one label on screen, or about to be.
@MainActor
private final class VegaTooltip {
    static let shared = VegaTooltip()
    private var owner: UUID?
    private var waiting: DispatchWorkItem?
    private var panel: NSPanel?
    private var monitor: Any?
    private var observer: (any NSObjectProtocol)?

    /// `control` is in its window, from the top; nil shows the label at the pointer, after a longer rest.
    func rest(on id: UUID, text: String, over control: CGRect?) {
        hide()
        owner = id
        let show = DispatchWorkItem { [weak self] in self?.show(text, over: control) }
        waiting = show
        DispatchQueue.main.asyncAfter(deadline: .now() + (control == nil ? 0.7 : 0.12), execute: show)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated { self?.hide() }
            return event
        }
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    func leave(_ id: UUID) {
        if owner == id { hide() }
    }

    private func hide() {
        owner = nil
        waiting?.cancel()
        waiting = nil
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
        panel.map { $0.parent?.removeChildWindow($0) }
        panel?.orderOut(nil)
        panel = nil
    }

    private func show(_ text: String, over control: CGRect?) {
        let pointer = NSEvent.mouseLocation
        // Only over one of Vega's own windows, and only while Vega is in front: a label must never float on its own.
        guard NSApp.isActive,
              let window = NSApp.orderedWindows.first(where: { $0.isVisible && $0.frame.contains(pointer) }) else { return }
        let screen = (NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let shape = NookDesign.Radius.shape(NookDesign.Tab.radius)
        let host = NSHostingView(rootView: Text(text)
            .font(NookDesign.Font.secondary)
            .foregroundStyle(Color.primary)
            .lineLimit(6)
            .frame(maxWidth: 320, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, NookDesign.Spacing.md + NookDesign.Spacing.xxs)
            .padding(.vertical, NookDesign.Spacing.sm)
            .frame(minHeight: 28)
            .background(shape.fill(.vegaPanel))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75))
            .fixedSize())
        let size = host.fittingSize
        // Under the pointer, as the system's is, or over it where the window ends: never on what is pointed at.
        var origin = MenuPlacement.below(CGRect(x: pointer.x, y: pointer.y - 14, width: 1, height: 28))
            .origin(of: size, in: window.frame, on: screen)
        if let control, let height = window.contentView?.bounds.height {
            let button = window.convertToScreen(CGRect(x: control.minX, y: height - control.maxY, width: control.width, height: control.height))
            let room = window.frame.intersection(screen).insetBy(dx: NookDesign.Spacing.xs, dy: 0)
            origin = CGPoint(x: max(room.minX, min(button.midX - size.width / 2, room.maxX - size.width)),
                             y: button.maxY + NookDesign.Spacing.xs)
        }
        let panel = NSPanel(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.appearance = window.effectiveAppearance
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.contentView = host
        window.addChildWindow(panel, ordered: .above)
        self.panel = panel
    }
}
#endif
