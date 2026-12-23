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
        SpaceLock.shared.onLock = { [weak self] in self?.spacesLocked($0) }
        SpaceLock.shared.followMac()
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Away: another app or profile in front, or nobody at the Mac.
                let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
                if NSApp.isActive, idle < 60, let window = self.windowRegistry?.activeWindow {
                    if let id = self.tabs.profileID(of: window) { lock.used(id) }
                    SpaceLock.shared.used(window.spaceID)
                }
                // A call or a video being watched is not being away, however long the mouse lies still.
                for session in self.tabs.sessions where self.isInUse(session) {
                    if let space = self.tabs.spaceID(of: session.itemID), let id = self.tabs.tree.dataStoreID(for: space) { lock.used(id) }
                    SpaceLock.shared.used(self.tabs.spaceID(of: session.itemID))
                }
                lock.lockIdle()
                SpaceLock.shared.lockIdle()
            }
        }
    }

    private func isInUse(_ session: PageSession) -> Bool { Calls.isCall(session) || session.isPlayingVideoWithSound }

    private func profilesLocked(_ ids: Set<UUID>) {
        VegaAppKitMenu.close()
        // Its Settings pages may be showing the profile; they are read again when opened.
        NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }?.close()
        for state in windowRegistry?.windows.values.filter({ tabs.profileID(of: $0).map(ids.contains) ?? false }) ?? [] {
            state.sidebarPiPController?.closeAndPause()
            state.commandPalette?.close()
            peekManager.dismissAll(in: state.id)
            guard let window = state.window else { continue }
            window.attachedSheet.map { window.endSheet($0) }
            for child in window.childWindows ?? [] { window.removeChildWindow(child); child.orderOut(nil) }
        }
        pauseLockedMedia()
    }

    /// A space locking takes its pages out of view: what floats over a window showing it goes, and its media stops.
    private func spacesLocked(_ ids: Set<UUID>) {
        for state in windowRegistry?.windows.values.filter({ $0.spaceID.map(ids.contains) ?? false }) ?? [] {
            state.sidebarPiPController?.closeAndPause()
            state.commandPalette?.close()
            peekManager.dismissAll(in: state.id)
            // Pop-ups over the sidebar and the favorite card show its favorites, tabs and mail.
            if FavoritePreview.shared.windowID == state.id { FavoritePreview.shared.dismiss() }
            guard let window = state.window else { continue }
            for child in window.childWindows ?? [] { window.removeChildWindow(child); child.orderOut(nil) }
        }
        pauseLockedMedia()
    }

    private func pauseLockedMedia() {
        for session in tabs.sessions where tabs.isLocked(item: session.itemID) {
            session.webView?.closeAllMediaPresentations(completionHandler: nil)
            (session.chromium as? ChromiumTabPage)?.returnToCall()
            // A call goes on behind the lock: pausing it would cut the person off.
            if Calls.isCall(session) { continue }
            if let chromium = session.chromium { chromium.pauseMedia() } else { session.webView?.pauseAllMediaPlayback(completionHandler: nil) }
        }
    }

    /// Before the window is gone: its profile may be one that locks with its last window.
    func profileWindowClosing(_ windowID: UUID) {
        guard let windows = windowRegistry?.windows, let closing = windows[windowID], let id = tabs.profileID(of: closing) else { return }
        if !windows.values.contains(where: { $0.id != windowID && tabs.profileID(of: $0) == id }) { ProfileLock.shared.windowClosed(id) }
    }
}
