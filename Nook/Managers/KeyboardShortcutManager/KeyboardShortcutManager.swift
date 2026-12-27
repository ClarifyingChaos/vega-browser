// Licensed under GPL-3.0. See LICENSE.
//
//  KeyboardShortcutManager.swift
//  Nook
//
//  Created by Jonathan Caudill on 09/30/2025.
//

import Foundation
import AppKit
import SwiftUI
import WebKit
import NookWeb

@MainActor
@Observable
class KeyboardShortcutManager {
    private let userDefaults = UserDefaults.standard
    private let shortcutsKey = "keyboard.shortcuts"
    private let shortcutsVersionKey = "keyboard.shortcuts.version"
    private let currentVersion = 14 // Increment when adding new shortcuts; 14 gave Switch Sidebar View back its keys where it had none; 13 left Cmd+Shift+E to Site Controls; 12 added Switch Sidebar View (Cmd+Opt+S); 11 added Pin/Unpin Tab (Cmd+D) and Stop Loading (Cmd+.); 10 added Go to Space 1-9 (Ctrl+1-9) and moved Next/Previous Space to Cmd+Opt+arrows

    /// Defaults that changed key: a user still on the old key gets the new one.
    private let movedDefaults: [(action: ShortcutAction, from: KeyCombination, version: Int)] = [
        (.nextSpace, KeyCombination(key: "]", modifiers: [.command, .control]), 10),
        (.previousSpace, KeyCombination(key: "[", modifiers: [.command, .control]), 10),
        (.installExtension, KeyCombination(key: "e", modifiers: [.command, .shift]), 13),
    ]

    /// Defaults to give back to an action left with no keys, where the keys are still free.
    /// Switch Sidebar View came out keyless on some Macs that updated to 12, and showed no shortcut.
    private let restoredDefaults: [(action: ShortcutAction, version: Int)] = [(.toggleSidebarView, 14)]

    /// Hash-based storage for O(1) lookup: ["cmd+t": KeyboardShortcut]
    private var shortcutMap: [String: KeyboardShortcut] = [:]
    
    /// Flag to prevent re-entrancy when forwarding events to WebView
    private var isForwardingEvent = false

    /// All shortcuts for UI display (sorted by display name)
    var shortcuts: [KeyboardShortcut] {
        Array(shortcutMap.values).sorted { $0.action.displayName < $1.action.displayName }
    }

    weak var browserManager: BrowserManager?
    weak var windowRegistry: WindowRegistry?
    
    /// Detector for website keyboard shortcut conflicts
    let websiteShortcutDetector = WebsiteShortcutDetector()

    init() {
        loadShortcuts()
        setupGlobalMonitor()
    }

    func setBrowserManager(_ manager: BrowserManager) {
        self.browserManager = manager
        self.windowRegistry = manager.windowRegistry
        self.websiteShortcutDetector.browserManager = manager
    }

    // MARK: - Persistence

    /// Nil for an action this version no longer has, so one of those can't lose the whole list.
    private struct SavedShortcut: Decodable {
        let shortcut: KeyboardShortcut?
        init(from decoder: Decoder) { shortcut = try? KeyboardShortcut(from: decoder) }
    }

    private func loadShortcuts() {
        let savedVersion = userDefaults.integer(forKey: shortcutsVersionKey)

        // Load from UserDefaults or use defaults
        if let data = userDefaults.data(forKey: shortcutsKey),
           let decoded = try? JSONDecoder().decode([SavedShortcut].self, from: data).compactMap(\.shortcut) {
            // Populate hash map from loaded shortcuts
            for shortcut in decoded {
                shortcutMap[shortcut.lookupKey] = shortcut
            }

            // Check if we need to merge new shortcuts
            if savedVersion < currentVersion {
                moveDefaults(since: savedVersion)
                mergeWithDefaults()
                restoreDefaults(since: savedVersion)
                userDefaults.set(currentVersion, forKey: shortcutsVersionKey)
            }
        } else {
            // Use defaults and populate hash map
            let defaults = KeyboardShortcut.defaultShortcuts
            for shortcut in defaults {
                shortcutMap[shortcut.lookupKey] = shortcut
            }
            userDefaults.set(currentVersion, forKey: shortcutsVersionKey)
            saveShortcuts()
        }
    }

    private func moveDefaults(since savedVersion: Int) {
        for moved in movedDefaults where moved.version > savedVersion {
            guard let old = shortcutMap[moved.from.lookupKey], old.action == moved.action,
                  let new = KeyboardShortcut.defaultShortcuts.first(where: { $0.action == moved.action }),
                  shortcutMap[new.keyCombination.lookupKey] == nil else { continue }
            var updated = old
            updated.keyCombination = new.keyCombination
            shortcutMap[old.keyCombination.lookupKey] = nil
            shortcutMap[updated.keyCombination.lookupKey] = updated
        }
        saveShortcuts()
    }

    private func restoreDefaults(since savedVersion: Int) {
        for restored in restoredDefaults where restored.version > savedVersion {
            guard let new = KeyboardShortcut.defaultShortcuts.first(where: { $0.action == restored.action }),
                  shortcutMap[new.lookupKey].map({ $0.action == restored.action }) ?? true else { continue }
            let current = shortcutMap.first { $0.value.action == restored.action }
            // Keys of the person's own choosing stay; only none, or switched off, is given back.
            if let current, current.value.isEnabled, !current.value.keyCombination.key.isEmpty { continue }
            if let current { shortcutMap[current.key] = nil }
            shortcutMap[new.lookupKey] = new
        }
        saveShortcuts()
    }

    private func mergeWithDefaults() {
        let defaultShortcuts = KeyboardShortcut.defaultShortcuts
        var needsUpdate = false

        for defaultShortcut in defaultShortcuts {
            // Check if this shortcut already exists (by action)
            if !shortcutMap.values.contains(where: { $0.action == defaultShortcut.action }) {
                // The map is keyed by key combination, so a new default on a key the user gave
                // another action would silently replace theirs. Theirs wins.
                guard shortcutMap[defaultShortcut.lookupKey] == nil else { continue }
                shortcutMap[defaultShortcut.lookupKey] = defaultShortcut
                needsUpdate = true
            }
        }

        if needsUpdate {
            saveShortcuts()
        }
    }

    private func saveShortcuts() {
        if let encoded = try? JSONEncoder().encode(shortcuts) {
            userDefaults.set(encoded, forKey: shortcutsKey)
        }
    }

    // MARK: - Public Interface

    /// O(1) lookup of shortcut by key combination
    func shortcut(for keyCombination: KeyCombination) -> KeyboardShortcut? {
        shortcutMap[keyCombination.lookupKey]
    }

    /// O(n) lookup of shortcut by action (for specific action queries)
    func shortcut(for action: ShortcutAction) -> KeyboardShortcut? {
        shortcutMap.values.first { $0.action == action && $0.isEnabled }
    }

    /// Sets an action's keys, or clears them with nil. Any other action on those keys is cleared.
    func updateShortcut(action: ShortcutAction, keyCombination: KeyCombination?) {
        guard var shortcut = shortcutMap.values.first(where: { $0.action == action }) else { return }
        shortcutMap.removeValue(forKey: shortcut.lookupKey)

        if let keyCombination, var holder = shortcutMap.removeValue(forKey: keyCombination.lookupKey) {
            holder.keyCombination = KeyCombination(key: "")
            holder.isEnabled = false
            shortcutMap[holder.lookupKey] = holder
        }

        shortcut.keyCombination = keyCombination ?? KeyCombination(key: "")
        shortcut.isEnabled = keyCombination != nil
        shortcutMap[shortcut.lookupKey] = shortcut
        saveShortcuts()
    }

    func resetToDefaults() {
        shortcutMap.removeAll()
        let defaults = KeyboardShortcut.defaultShortcuts
        for shortcut in defaults {
            shortcutMap[shortcut.lookupKey] = shortcut
        }
        saveShortcuts()
    }

    // MARK: - Conflict Detection

    func hasConflict(keyCombination: KeyCombination, excludingAction: ShortcutAction? = nil) -> ShortcutAction? {
        guard let shortcut = shortcutMap[keyCombination.lookupKey],
              shortcut.isEnabled else {
            return nil
        }

        if shortcut.action != excludingAction {
            return shortcut.action
        }
        return nil
    }

    func isValidKeyCombination(_ keyCombination: KeyCombination) -> Bool {
        // Basic validation - ensure it's not empty and has at least one modifier
        guard !keyCombination.key.isEmpty else { return false }

        // Require at least one modifier for most keys (except function keys, etc.)
        let functionKeys = ["f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12",
                           "escape", "delete", "forwarddelete", "home", "end", "pageup", "pagedown",
                           "help", "tab", "return", "space", "uparrow", "downarrow", "leftarrow", "rightarrow"]

        if functionKeys.contains(keyCombination.key.lowercased()) {
            return true
        }

        return !keyCombination.modifiers.isEmpty
    }

    // MARK: - Shortcut Execution

    func executeShortcut(_ event: NSEvent) -> Bool {
        // Prevent re-entrancy when forwarding events to WebView
        guard !isForwardingEvent else {
            return false
        }
        // Over a locked window only the menu bar's own keys work.
        if let registry = windowRegistry, registry.activeWindowId != nil, registry.activeWindow == nil { return false }

        // A page or text field gets Undo first; whatever it leaves reaches the Undo menu item.
        if Self.textHasFocus, let combo = KeyCombination(from: event), shortcutMap[combo.lookupKey]?.action == .undoCloseTab {
            return false
        }

        // If the key window is not a Nook browser window (e.g. Settings), let the event
        // pass through so standard macOS shortcuts (Cmd+W to close, etc.) work normally
        if let keyWindow = NSApp.keyWindow,
           !(windowRegistry?.windows.values.contains(where: { $0.window === keyWindow }) ?? false) {
            return false
        }

        // The page gets zoom keys first, as in Safari and Chrome (Figma zooms its own canvas). One it leaves comes back.
        if let zoom = zoomAction(for: event) {
            let page = (event.window ?? NSApp.keyWindow)?.firstResponder
            if let back = offeredZoom.firstIndex(where: { $0.event === event }) {
                // Another page by now, after a slow answer: the zoom was not meant for it.
                guard offeredZoom.remove(at: back).page == page.map(ObjectIdentifier.init) else { return true }
            } else if let page, page is WKWebView || page is ChromiumPageView {
                offeredZoom = offeredZoom.suffix(7) + [(event, ObjectIdentifier(page))]
                (page as? ChromiumPageView)?.page?.offerZoom(event)
                return page is ChromiumPageView
            }
            executeAction(zoom)
            return true
        }

        let keyCode = event.keyCode
        if keyCode == 36 || keyCode == 76 { // 36 = Return, 76 = Enter (numpad)
            let hasModifiers = event.modifierFlags.contains(.command) ||
                              event.modifierFlags.contains(.option) ||
                              event.modifierFlags.contains(.control) ||
                              event.modifierFlags.contains(.shift)
            if !hasModifiers {
                return false
            }
        }

        // Arrow keys and other navigation keys should pass through to the WebView
        // UNLESS they have modifiers (cmd, option, etc.) - those might be Nook shortcuts
        let navigationKeyCodes: Set<UInt16> = [
            123, // left arrow
            124, // right arrow
            125, // down arrow
            126, // up arrow
            115, // home
            119, // end
            116, // page up
            121, // page down
        ]
        if navigationKeyCodes.contains(keyCode) {
            // If arrow keys have modifiers, don't pass through - let them be checked as shortcuts
            // This prevents the "bonk" sound when using combo shortcuts like cmd+option+arrow
            let hasModifiers = event.modifierFlags.contains(.command) ||
                              event.modifierFlags.contains(.option) ||
                              event.modifierFlags.contains(.control) ||
                              event.modifierFlags.contains(.shift)
            if !hasModifiers {
                return false // Pass through for pure navigation (no modifiers)
            }
            // Has modifiers - continue to check if it's a Nook shortcut
        }
        
        guard let keyCombination = KeyCombination(from: event) else { 
            return false
        }
        

        guard let shortcut = shortcutMap[keyCombination.lookupKey],
              shortcut.isEnabled else {
            return false
        }
        

        // MARK: - Website Shortcut Conflict Resolution
        // Check if this shortcut conflicts with a website shortcut
        // Peek covers the tab the detector would look at, so its keys never yield to the site below.
        if let windowId = windowRegistry?.activeWindow?.id,
           browserManager?.peekManager.page(in: windowId) == nil {
            let shouldPass = websiteShortcutDetector.shouldPassToWebsite(
                keyCombination,
                windowId: windowId,
                nookActionName: shortcut.action.displayName
            )
            
            if shouldPass {
                // First press: Forward event directly to the WebView
                forwardEventToWebView(event)
                return true // We handled it (by forwarding)
            }
        }

        // Read now: the action runs on the next turn of the run loop, when this event is gone.
        lastShortcutWasControlTab = Self.isControlTab(event)
        executeAction(shortcut.action)
        return true
    }

    /// Zoom keys the page was offered. One it used never comes back, so only the last few are kept.
    private var offeredZoom: [(event: NSEvent, page: ObjectIdentifier)] = []

    /// The zoom a key asks for. ⌘= is ⌘+ without Shift, as every browser takes it.
    private func zoomAction(for event: NSEvent) -> ShortcutAction? {
        guard let keys = KeyCombination(from: event) else { return nil }
        let plus = keys.key == "=" || keys.key == "+" ? KeyCombination(key: "+", modifiers: keys.modifiers.subtracting(.shift)) : keys
        return [keys, plus].compactMap { shortcutMap[$0.lookupKey] }
            .first { $0.isEnabled && [.zoomIn, .zoomOut, .actualSize].contains($0.action) }?.action
    }

    /// Whether the shortcut being run came from Control-Tab, which opens the tab switcher.
    private var lastShortcutWasControlTab = false
    
    /// Forward a keyboard event directly to the active WebView
    private func forwardEventToWebView(_ event: NSEvent) {
        guard let windowState = windowRegistry?.activeWindow,
              let tabId = windowState.selectedItemID else { return }
        
        // Set flag to prevent re-entrancy
        isForwardingEvent = true
        defer { isForwardingEvent = false }

        // Chromium takes the key itself, as a person's.
        if let page = browserManager?.tabs.session(for: tabId)?.chromium?.pageView {
            page.window?.makeFirstResponder(page)
            return page.keyDown(with: event)
        }
        guard let webView = browserManager?.getWebView(for: tabId, in: windowState.id) else { return }
        
        // Make the WebView the first responder if it isn't already
        if webView.window?.firstResponder != webView {
            webView.window?.makeFirstResponder(webView)
        }
        
        // Once, as a person's: a script's event beside it made Figma act twice on one press.
        webView.keyDown(with: event)
    }
    
    private static func isControlTab(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.keyCode == 48 else { return false } // Tab
        return event.modifierFlags.contains(.control) && !event.modifierFlags.contains(.command)
    }

    func executeAction(_ action: ShortcutAction) { // FORK: menu bar items reuse it
        guard let browserManager = browserManager else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let tabs = browserManager.tabs
            let window = self.windowRegistry?.activeWindow

            switch action {
            // Navigation
            case .goBack:
                // Use window-specific webview like the UI buttons do
                if let page = WebAppWindow.front?.page ?? window.flatMap({ browserManager.peekManager.page(in: $0.id) }) {
                    page.goBack()
                } else if let window, let session = tabs.controllableSession(in: window) {
                    session.goBack(in: browserManager.getWebView(for: session.itemID, in: window.id))
                }
            case .goForward:
                // Use window-specific webview like the UI buttons do
                if let page = WebAppWindow.front?.page ?? window.flatMap({ browserManager.peekManager.page(in: $0.id) }) {
                    page.goForward()
                } else if let window, let session = tabs.controllableSession(in: window) {
                    session.goForward(in: browserManager.getWebView(for: session.itemID, in: window.id))
                }
            case .refresh:
                browserManager.refreshCurrentTabInActiveWindow()
            case .clearCookiesAndRefresh:
                browserManager.clearCurrentPageCookies(thenRefresh: true)

            // Tab Management
            case .newTab:
                self.windowRegistry?.activeWindow?.commandPalette?.open()
            case .closeTab:
                // Settings or another window of its own in front: Cmd+W closes that, not the browser window behind it.
                if let key = NSApp.keyWindow, key.parent == nil, !(key is NSPanel), key.styleMask.contains(.closable),
                   self.windowRegistry?.windows.values.contains(where: { $0.window === key }) == false {
                    key.performClose(nil)
                } else if let window, !window.isCommandPaletteVisible {
                    // The preview first; with no tab open (the empty space), Cmd+W closes the window.
                    if browserManager.peekManager.page(in: window.id) != nil {
                        browserManager.peekManager.dismissPeek(in: window.id)
                    } else if window.selectedItemID == nil {
                        window.window?.performClose(nil)
                    } else {
                        tabs.closeSelected(in: window)
                    }
                }
            case .undoCloseTab:
                if let window { tabs.undoLast(in: window) }
            case .nextTab, .previousTab:
                guard let window else { break }
                let step = action == .nextTab ? 1 : -1
                // Control-Tab is Arc's switcher over recent tabs; any other key a person gave these
                // actions keeps stepping through the sidebar in order.
                if self.lastShortcutWasControlTab {
                    TabSwitcher.step(step, in: window, tabs: tabs)
                } else if step > 0 {
                    tabs.selectNext(in: window)
                } else {
                    tabs.selectPrevious(in: window)
                }
            case .goToTab1, .goToTab2, .goToTab3, .goToTab4, .goToTab5, .goToTab6, .goToTab7, .goToTab8:
                let tabIndex = Int(action.rawValue.components(separatedBy: "_").last ?? "0") ?? 1
                if let window { tabs.select(index: tabIndex - 1, in: window) }
            case .goToLastTab:
                if let window { tabs.selectLast(in: window) }
            case .duplicateTab:
                if let window, let selected = window.selectedItemID { tabs.duplicate(selected, in: window) }
            case .toggleTopBarAddressView:
                browserManager.toggleTopBarAddressView()

            // Space Management
            case .nextSpace:
                if let window { tabs.selectNextSpace(in: window) }
            case .previousSpace:
                if let window { tabs.selectPreviousSpace(in: window) }
            case .goToSpace1, .goToSpace2, .goToSpace3, .goToSpace4, .goToSpace5, .goToSpace6, .goToSpace7, .goToSpace8, .goToSpace9:
                if let window, let index = action.spaceIndex { tabs.selectSpace(at: index, in: window) }

            // Window Management
            case .newWindow:
                browserManager.createNewWindow()
            case .closeWindow:
                browserManager.closeActiveWindow()
            case .closeBrowser:
                browserManager.showQuitDialog()
            case .toggleFullScreen:
                browserManager.toggleFullScreenForActiveWindow()

            // Tools & Features
            case .openCommandPalette:
                self.windowRegistry?.activeWindow?.commandPalette?.open()
            case .openDevTools:
                browserManager.openWebInspector()
            case .pickElement:
                browserManager.startElementPicker()
            case .viewDownloads:
                browserManager.showDownloads()
            case .viewHistory:
                browserManager.showHistory()
            case .expandAllFolders:
                if let spaceID = window?.spaceID { tabs.setAllFolders(open: true, space: spaceID) }

            // NEW: Missing actions that were only in NookCommands
            case .focusAddressBar:
                let currentURL = tabs.activeWindowSession?.url.absoluteString ?? ""
                self.windowRegistry?.activeWindow?.commandPalette?.open(prefill: currentURL, navigateCurrentTab: true)
            case .findInPage:
                browserManager.showFindBar()
            case .zoomIn:
                browserManager.zoomInCurrentTab()
            case .zoomOut:
                browserManager.zoomOutCurrentTab()
            case .actualSize:
                browserManager.resetZoomCurrentTab()

            // NEW: Menu actions that were missing ShortcutAction definitions
            case .toggleSidebar:
                browserManager.toggleSidebar()
            case .toggleSidebarView:
                browserManager.toggleSidebarView()
            case .toggleAIAssistant:
                browserManager.toggleAISidebar()
            case .togglePictureInPicture:
                tabs.activeWindowSession?.requestPictureInPicture()
            case .copyCurrentURL:
                browserManager.copyCurrentURL()
            case .printPage:
                browserManager.printCurrentPage()
            case .hardReload:
                browserManager.hardReloadCurrentPage()
            case .muteUnmuteAudio:
                tabs.activeWindowSession?.toggleMute()
            case .installExtension:
                browserManager.showExtensionInstallDialog()
            case .customizeSpaceGradient:
                browserManager.showSpaceSettings()
            case .organizeTabs:
                NotificationCenter.default.post(name: .organizeTabsRequested, object: nil)
            case .togglePinTab:
                browserManager.togglePinCurrentTab()
            case .stopLoading:
                browserManager.stopLoadingCurrentPage()
            }

        }
    }

    /// A web page or native text field has keyboard focus, so Undo means its edits.
    static var textHasFocus: Bool {
        let responder = NSApp.keyWindow?.firstResponder
        return responder is NSTextView || responder is WKWebView || responder is ChromiumPageView
    }

    // MARK: - Global Event Monitoring

    nonisolated(unsafe) private var eventMonitor: Any?

    private func setupGlobalMonitor() {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self else { return event }

            // Try to execute shortcut - if handled, consume event
            if self.executeShortcut(event) {
                return nil // Consume the event
            }

            // Nor do an extension's over a locked window.
            if let registry = self.windowRegistry, registry.activeWindowId != nil, registry.activeWindow == nil { return event }

            // Forward unhandled key events to extension commands (chrome.commands API).
            // This enables extension keyboard shortcuts like Bitwarden's Ctrl+Shift+L.
            if ExtensionSetRegistry.shared.browserManager?.extensionManager(for: nil)?.tryPerformExtensionCommand(for: event) == true {
                return nil
            }

            return event // Pass through
        }
        self.eventMonitor = monitor
    }

    deinit {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor as! NSObjectProtocol)
        }
    }
}

// MARK: - Notification
extension Notification.Name {
    static let organizeTabsRequested = Notification.Name("organizeTabsRequested")
}
