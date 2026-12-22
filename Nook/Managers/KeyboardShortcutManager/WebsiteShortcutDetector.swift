// Licensed under GPL-3.0. See LICENSE.
//
//  WebsiteShortcutDetector.swift
//  Nook
//
//  Created by AI Assistant on 2025.
//
//  Detects keyboard shortcut conflicts between Nook and websites.
//  Implements the "double-press" system: first press goes to website,
//  second press within 1 second goes to Nook.
//

import Foundation
import AppKit

// MARK: - Website Shortcut Detector

@MainActor
class WebsiteShortcutDetector {
    /// Pending shortcut presses waiting for a second press (windowId -> pending info)
    private var pendingShortcuts: [UUID: PendingShortcut] = [:]
    /// The timeout duration for double-press detection (1 second as specified)
    private let conflictTimeout: TimeInterval = 1.0
    /// The browser whose tab in front says which site's shortcuts count.
    weak var browserManager: BrowserManager?

    /// Determine if this key press should pass through to the website
    /// Returns true if this is the FIRST press of a conflicting shortcut
    /// Also triggers the conflict toast and sets pending state
    func shouldPassToWebsite(
        _ keyCombination: KeyCombination,
        windowId: UUID,
        nookActionName: String
    ) -> Bool {
        guard WebsiteShortcutProfile.isFeatureEnabled, let url = browserManager?.tabs.activeWindowSession?.url,
              let profile = WebsiteShortcutProfile.knownProfiles.first(where: { $0.matches(url: url) }),
              let websiteShortcut = profile.hasShortcut(matching: keyCombination) else { return false }

        // Clean up expired entries on-demand instead of polling
        cleanupExpiredPendingShortcuts()

        let now = Date()
        
        // Check if there's already a pending shortcut for this window
        if let pending = pendingShortcuts[windowId],
           pending.keyCombination == keyCombination,
           now.timeIntervalSince(pending.timestamp) <= conflictTimeout {
            // This is the SECOND press within timeout - clear pending and return false
            // so Nook can capture it
            pendingShortcuts.removeValue(forKey: windowId)
            return false
        }
        
        // This is the FIRST press - set pending state and show toast
        pendingShortcuts[windowId] = PendingShortcut(
            keyCombination: keyCombination,
            timestamp: now,
            websiteName: profile.name
        )
        
        // Show conflict toast via notification
        let conflictInfo = ShortcutConflictInfo(
            keyCombination: keyCombination,
            websiteName: profile.name,
            websiteShortcutDescription: websiteShortcut.description,
            nookActionName: nookActionName,
            windowId: windowId
        )
        postConflictNotification(conflictInfo)
        
        return true
    }
    
    // MARK: - Private Methods

    private func cleanupExpiredPendingShortcuts() {
        let now = Date()
        let expiredWindows = pendingShortcuts.filter { now.timeIntervalSince($0.value.timestamp) > 1.5 }
            .map { $0.key }
        
        for windowId in expiredWindows {
            pendingShortcuts.removeValue(forKey: windowId)
        }
    }
    
    private func postConflictNotification(_ info: ShortcutConflictInfo) {
        NotificationCenter.default.post(
            name: .shortcutConflictDetected,
            object: nil,
            userInfo: ["conflictInfo": info]
        )
    }
}

// MARK: - Pending Shortcut

private struct PendingShortcut {
    let keyCombination: KeyCombination
    let timestamp: Date
    let websiteName: String
}

// MARK: - Notification Names

extension Notification.Name {
    /// Posted when a keyboard shortcut conflict is detected
    /// UserInfo contains "conflictInfo": ShortcutConflictInfo
    static let shortcutConflictDetected = Notification.Name("shortcutConflictDetected")
    
    /// Posted when a shortcut conflict toast should be dismissed
    static let shortcutConflictDismissed = Notification.Name("shortcutConflictDismissed")
}
