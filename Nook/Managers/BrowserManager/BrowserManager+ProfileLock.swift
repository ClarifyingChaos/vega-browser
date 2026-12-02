// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserManager+ProfileLock.swift
//  Nook
//
//  FORK: what happens to a profile's windows as it locks, and when it does.
//

import AppKit
import CoreGraphics
import NookUI
import NookWeb

extension BrowserManager {
    func startProfileLock() {
        let lock = ProfileLock.shared
        lock.onLock = { [weak self] in self?.profilesLocked($0) }
        lock.followMac()
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Away: another app or profile in front, or nobody at the Mac.
                let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
                if NSApp.isActive, idle < 60, let window = self.windowRegistry?.activeWindow, let id = self.tabs.profileID(of: window) { lock.used(id) }
                // A call or a video being watched is not being away, however long the mouse lies still.
                for session in self.tabs.sessions where self.isInUse(session) {
                    if let space = self.tabs.spaceID(of: session.itemID), let id = self.tabs.tree.dataStoreID(for: space) { lock.used(id) }
                }
                lock.lockIdle()
            }
        }
    }

    private func isCall(_ session: PageSession) -> Bool {
        session.webView.map(CallControls.isCapturing) == true
            || CallControls.isMeetingSite(session.url) && (session.hasPlayingAudio || session.hasPlayingVideo)
    }

    private func isInUse(_ session: PageSession) -> Bool { isCall(session) || session.isPlayingVideoWithSound }

    private func profilesLocked(_ ids: Set<UUID>) {
        VegaAppKitMenu.close()
        // Its Settings pages may be showing the profile; they are read again when opened.
        NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }?.close()
        for state in windowRegistry?.windows.values.filter({ tabs.profileID(of: $0).map(ids.contains) ?? false }) ?? [] {
            state.sidebarPiPController?.close()
            state.commandPalette?.close()
            peekManager.dismissAll(in: state.id)
            guard let window = state.window else { continue }
            window.attachedSheet.map { window.endSheet($0) }
            for child in window.childWindows ?? [] { window.removeChildWindow(child); child.orderOut(nil) }
        }
        for session in tabs.sessions where tabs.isLocked(item: session.itemID) {
            session.webView?.closeAllMediaPresentations(completionHandler: nil)
            // A call goes on behind the lock: pausing it would cut the person off.
            if !isCall(session) { session.webView?.pauseAllMediaPlayback(completionHandler: nil) }
        }
    }

    /// Before the window is gone: its profile may be one that locks with its last window.
    func profileWindowClosing(_ windowID: UUID) {
        guard let windows = windowRegistry?.windows, let closing = windows[windowID], let id = tabs.profileID(of: closing) else { return }
        if !windows.values.contains(where: { $0.id != windowID && tabs.profileID(of: $0) == id }) { ProfileLock.shared.windowClosed(id) }
    }
}
