// Licensed under GPL-3.0. See LICENSE.
//
//  FullScreenButtons.swift
//  Nook
//
//  Full screen puts the window buttons away, and the sidebar takes their room, until the pointer reaches the top
//  edge. There macOS brings its menu bar back, and the sidebar makes room below it for Vega's own buttons. The
//  title bar macOS would lay under the menu bar is hidden: it covered them.
//

import AppKit
import SwiftUI
import NookDesign
import NookWeb

extension EnvironmentValues {
    /// A full screen window's buttons are out of sight: whatever keeps room for them takes it back.
    @Entry var windowButtonsAway = false
    /// How far the menu bar reaches over a full screen window while it shows: the sidebar starts below it.
    @Entry var menuBarCover: CGFloat = 0
}

struct FullScreenButtons: ViewModifier {
    let windowState: BrowserWindowState
    @State private var isFullScreen = false
    @State private var isRevealed = false
    @State private var monitors: [Any] = []

    /// How close to the top edge brings them, and how far below it lets them go: past their own foot.
    private static let reveal: CGFloat = 6, leave: CGFloat = 140

    func body(content: Content) -> some View {
        content
            .environment(\.windowButtonsAway, isFullScreen && !isRevealed)
            .environment(\.menuBarCover, isFullScreen && isRevealed ? menuBarCover : 0)
            .onAppear { follow(windowState.window?.styleMask.contains(.fullScreen) == true) }
            .onDisappear { follow(false) }
            // As the transition starts, so the sidebar is already in place when it ends.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { note in
                if note.object as? NSWindow === windowState.window { follow(true) }
            }
            // macOS moves the title bar to a window of its own once the transition is over.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
                if note.object as? NSWindow === windowState.window { showTitleBar(false) }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { note in
                guard note.object as? NSWindow === windowState.window else { return }
                showTitleBar(true)
                follow(false)
            }
    }

    private func follow(_ fullScreen: Bool) {
        isFullScreen = fullScreen
        isRevealed = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        guard fullScreen else { return }
        // The pointer over the menu bar is the system's, so it is watched from both sides.
        let moved = { @MainActor in look() }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { event in
            MainActor.assumeIsolated { moved() }
            return event
        }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { _ in
            MainActor.assumeIsolated { moved() }
        }) { monitors.append(global) }
    }

    /// The system's title bar, which in full screen macOS keeps in a window of its own. All its contents go:
    /// hiding the bar's views left its backing painted over ours.
    private func showTitleBar(_ shown: Bool) {
        guard let bar = windowState.window?.standardWindowButton(.closeButton)?.window,
              bar !== windowState.window else { return }
        // Not its opacity: macOS sets that back as it slides the bar down.
        bar.contentView?.isHidden = !shown
        bar.ignoresMouseEvents = !shown
    }

    /// Nothing where the person keeps the menu bar showing: the window already starts below it.
    private var menuBarCover: CGFloat {
        guard let window = windowState.window, let screen = window.screen,
              window.frame.maxY >= screen.frame.maxY else { return 0 }
        return max(NSApp.mainMenu?.menuBarHeight ?? 0, NSStatusBar.system.thickness)
    }

    private func look() {
        guard let frame = windowState.window?.frame else { return }
        let pointer = NSEvent.mouseLocation
        let depth = frame.maxY - pointer.y
        let across = pointer.x >= frame.minX && pointer.x <= frame.maxX
        let next = across && (depth <= Self.reveal || (isRevealed && depth <= Self.leave))
        guard next != isRevealed else { return }
        // Again at each reveal: macOS brings the bar back along with the menu bar.
        if next { showTitleBar(false) }
        withAnimation(NookDesign.Motion.standard) { isRevealed = next }
    }
}
