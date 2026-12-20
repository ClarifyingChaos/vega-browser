// Licensed under GPL-3.0. See LICENSE.
//
//  NookCommands.swift
//  Nook
//
//  Menu bar commands for the Nook browser application
//

import AppKit
import SwiftUI
import WebKit
import NookWeb
import NookDesign
import NookSettings
import NookTabsCore

struct NookCommands: Commands {
    let browserManager: BrowserManager
    let windowRegistry: WindowRegistry
    let shortcutManager: KeyboardShortcutManager
    let tabOrganizerManager: TabOrganizerManager
    @Environment(\.openSettings) private var openSettings
    @Environment(\.nookSettings) var nookSettings
    @ObservedObject private var easels = EaselStore.shared

    init(browserManager: BrowserManager, windowRegistry: WindowRegistry, shortcutManager: KeyboardShortcutManager, tabOrganizerManager: TabOrganizerManager) {
        self.browserManager = browserManager
        self.windowRegistry = windowRegistry
        self.shortcutManager = shortcutManager
        self.tabOrganizerManager = tabOrganizerManager
    }

    // MARK: - Dynamic Keyboard Shortcuts

    /// Returns the key equivalent for a given action, or nil if disabled
    private func keyEquivalent(for action: ShortcutAction) -> KeyEquivalent? {
        guard let shortcut = shortcutManager.shortcut(for: action),
              shortcut.isEnabled else { return nil }
        // Handle special keys
        switch shortcut.keyCombination.key.lowercased() {
        case "return", "enter": return .return
        case "escape", "esc": return .escape
        case "delete", "backspace": return .delete
        case "tab": return .tab
        case "space": return .space
        case "up", "uparrow": return .upArrow
        case "down", "downarrow": return .downArrow
        case "left", "leftarrow": return .leftArrow
        case "right", "rightarrow": return .rightArrow
        case "home": return .home
        case "end": return .end
        case "pageup": return .pageUp
        case "pagedown": return .pageDown
        case "clear": return .clear
        default:
            // Handle single character keys
            if shortcut.keyCombination.key.count == 1,
               let char = shortcut.keyCombination.key.first {
                return KeyEquivalent(char)
            }
            return nil
        }
    }

    /// Returns the event modifiers for a given action
    private func eventModifiers(for action: ShortcutAction) -> EventModifiers {
        guard let shortcut = shortcutManager.shortcut(for: action),
              shortcut.isEnabled else { return [] }
        var modifiers: EventModifiers = []
        if shortcut.keyCombination.modifiers.contains(.command) { modifiers.insert(.command) }
        if shortcut.keyCombination.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if shortcut.keyCombination.modifiers.contains(.option) { modifiers.insert(.option) }
        if shortcut.keyCombination.modifiers.contains(.control) { modifiers.insert(.control) }
        return modifiers
    }

    /// View extension to apply dynamic keyboard shortcut if enabled
    private func dynamicShortcut(_ action: ShortcutAction) -> some ViewModifier {
        DynamicShortcutModifier(
            keyEquivalent: keyEquivalent(for: action),
            modifiers: eventModifiers(for: action)
        )
    }

    private func spaceShortcut(_ index: Int) -> DynamicShortcutModifier {
        guard let action = ShortcutAction.goToSpaceActions[safe: index] else {
            return DynamicShortcutModifier(keyEquivalent: nil, modifiers: [])
        }
        return DynamicShortcutModifier(keyEquivalent: keyEquivalent(for: action), modifiers: eventModifiers(for: action))
    }

    private var page: PageSession? { browserManager.tabs.activeWindowSession }
    private var window: BrowserWindowState? { windowRegistry.activeWindow }

    // The menu bar as the approved mockup has it: short menus in sections, a submenu for more than three of a kind.
    var body: some Commands {
        appMenu
        fileMenu
        editMenu
        viewMenu
        tabsMenu
        historyMenu
        spacesMenu
        privacyMenu
        extensionsMenu
        windowAndHelp
    }

    @CommandsBuilder private var appMenu: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .windowList) {}
        // The system's Close and Close All repeat Close Window.
        CommandGroup(replacing: .saveItem) {}
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { browserManager.appDelegate?.updaterController.checkForUpdates(nil) }
            Button("Make Vega Default Browser") { browserManager.setAsDefaultBrowser() }
        }
        // The Settings scene supplies the standard Settings… item at ⌘,
        CommandGroup(after: .appSettings) {
            Button("Import from Another Browser…") {
                browserManager.dialogManager.showDialog(BrowserImportDialog(onCancel: { browserManager.dialogManager.closeDialog() }))
            }
        }
        // Through showQuitDialog(), which respects "warn before quitting".
        CommandGroup(replacing: .appTermination) {
            Button("Quit Vega") { browserManager.showQuitDialog() }
                .keyboardShortcut("q", modifiers: .command)
        }
    }

    @CommandsBuilder private var fileMenu: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Tab") { window?.commandPalette?.open() }
                .modifier(dynamicShortcut(.newTab))
            Button("New Window") { browserManager.createWindowForActiveProfile() }
                .modifier(dynamicShortcut(.newWindow))
            Button("New Incognito Window") { browserManager.createIncognitoWindow() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            // FORK: one window per person, as in Chrome: a profile's own window.
            if browserManager.tabs.profiles.count > 1 {
                Menu("New Window for Profile") {
                    ForEach(browserManager.tabs.profiles) { profile in
                        Button(profile.name) { browserManager.openWindow(forProfile: profile.id) }
                    }
                }
            }
            Menu("Other Windows") {
                Button("Blank Window") { browserManager.openBlankWindow() }
                Button("Little Window") { browserManager.openLittleArcWindow() }
                    .keyboardShortcut("n", modifiers: [.command, .option])
            }
            Divider()
            Button("Open Location…") {
                window?.commandPalette?.open(prefill: page?.url.absoluteString ?? "", navigateCurrentTab: true)
            }
            .modifier(dynamicShortcut(.focusAddressBar))
            .disabled(page == nil)
            Divider()
            Button("Close Tab") { shortcutManager.executeAction(.closeTab) }
                .modifier(dynamicShortcut(.closeTab))
                .disabled(window == nil)
            Button("Close Window") { shortcutManager.executeAction(.closeWindow) }
                .modifier(dynamicShortcut(.closeWindow))
                .disabled(window == nil)
            Divider()
            Menu("Capture") {
                Button("Capture…") { browserManager.startCapture() }
                    .keyboardShortcut("2", modifiers: [.command, .shift])
                Button("Visible Area…") { browserManager.capturePage(fullPage: false) }
                    .keyboardShortcut("4", modifiers: [.command, .shift, .option])
                Button("Full Page…") { browserManager.capturePage(fullPage: true) }
                    .keyboardShortcut("5", modifiers: [.command, .shift, .option])
            }
            .disabled(page == nil)
            Button("Cast…") { browserManager.castPage() }
                .disabled(page == nil)
            Button("Save Page As…") { browserManager.savePageAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(page == nil)
            Button("Print…") { browserManager.printCurrentPage() }
                .modifier(dynamicShortcut(.printPage))
                .disabled(page == nil)
        }
    }

    @CommandsBuilder private var editMenu: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") {
                // A Chromium page keeps its edits in the helper, so its Undo always goes to the page.
                let responder = NSApp.keyWindow?.firstResponder
                if KeyboardShortcutManager.textHasFocus, responder is ChromiumPageView || responder?.undoManager?.canUndo == true {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                } else if let window {
                    browserManager.tabs.undoLast(in: window)
                }
            }
            .modifier(dynamicShortcut(.undoCloseTab))
            Button("Redo") { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        // FORK: Edit gains Find and the URL copies, where Dia and Safari keep them.
        CommandGroup(after: .pasteboard) {
            Divider()
            Menu("Copy Link") {
                Button("Copy URL") { browserManager.copyCurrentURL() }
                    .modifier(dynamicShortcut(.copyCurrentURL))
                Button("Copy as Markdown") {
                    guard let page else { return }
                    let title = page.title.replacingOccurrences(of: "]", with: "\\]")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("[\(title)](\(page.url.absoluteString))", forType: .string)
                }
                Button("Copy as Quote") { browserManager.copyURLAsQuote() }
            }
            .disabled(page == nil)
            Menu("Find") {
                Button("Find in Page…") { browserManager.showFindBar() }
                    .modifier(dynamicShortcut(.findInPage))
                Button("Find Next") { browserManager.findManager.findNext() }
                    .keyboardShortcut("g", modifiers: .command)
                // ⇧⌘G is Space Theme, so this one has no key.
                Button("Find Previous") { browserManager.findManager.findPrevious() }
            }
            .disabled(page == nil)
        }
    }

    @CommandsBuilder private var viewMenu: some Commands {
        // FORK: in the View menu, as Safari and Dia have them.
        CommandGroup(after: .toolbar) {
            Button(window?.isSidebarVisible == false ? "Show Sidebar" : "Hide Sidebar") { browserManager.toggleSidebar() }
                .modifier(dynamicShortcut(.toggleSidebar))
            Button("Switch Sidebar View") { browserManager.toggleSidebarView() }
                .modifier(dynamicShortcut(.toggleSidebarView))
            Button(window?.isSidebarAIChatVisible == true ? "Hide AI Assistant" : "Show AI Assistant") { browserManager.toggleAISidebar() }
                .modifier(dynamicShortcut(.toggleAIAssistant))
                .disabled(!nookSettings.showAIAssistant)
            Button("Show Library") { if let window { LibraryMotion.present(window) } }
                .disabled(window == nil)
            Divider()
            // The app's own settings object: in Commands, @Environment(\.nookSettings) is a separate default copy.
            Button(browserManager.nookSettings?.topBarAddressView == true ? "Hide Toolbar" : "Show Toolbar") { browserManager.toggleTopBarAddressView() }
                .modifier(dynamicShortcut(.toggleTopBarAddressView))
            Toggle("Show Full URL", isOn: Binding(get: { FullURLDisplay.shared.isOn }, set: { FullURLDisplay.shared.isOn = $0 }))
            Divider()
            Menu("Split View") {
                Button("Add Split View") { browserManager.addSplitView() }
                    .keyboardShortcut("=", modifiers: [.command, .control])
                    .disabled(window?.selectedItemID == nil)
                Button("Close This Pane") { browserManager.closeActiveSplitPane() }
                    .disabled(window?.split == nil)
                Button("Next Pane") { browserManager.focusSplitPane() }
                    .keyboardShortcut("]", modifiers: [.command, .option])
                    .disabled(window?.split == nil)
                Button("Previous Pane") { browserManager.focusSplitPane() }
                    .keyboardShortcut("[", modifiers: [.command, .option])
                    .disabled(window?.split == nil)
                Button("Separate Page") { if let window { browserManager.separateSplit(in: window) } }
                    .disabled(window?.split == nil)
            }
            Divider()
            Button("Reload Page") { browserManager.refreshCurrentTabInActiveWindow() }
                .modifier(dynamicShortcut(.refresh))
                .disabled(page == nil)
            Button("Hard Reload") { browserManager.hardReloadCurrentPage() }
                .modifier(dynamicShortcut(.hardReload))
                .disabled(page == nil)
            Button("Reload with Standard Fingerprinting Protection") { page?.reloadWithoutEnhancedFingerprintingProtection() }
                .disabled(page?.usesEnhancedFingerprintingProtection != true)
            Button("Stop Loading") { browserManager.stopLoadingCurrentPage() }
                .modifier(dynamicShortcut(.stopLoading))
                .disabled(page?.isLoading != true)
            Divider()
            Button(page?.isReaderActive == true ? "Hide Reader" : "Show Reader") { page?.toggleReader() }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(page?.canShowReader != true)
            Button(page?.isTranslated == true ? "Show Original" : "Translate Page") { page?.toggleTranslation() }
                .disabled(page?.canTranslate != true)
            Button("Picture in Picture") { page?.requestPictureInPicture() }
                .modifier(dynamicShortcut(.togglePictureInPicture))
                .disabled(!(page.map { $0.hasVideoContent || $0.hasPiPActive } ?? false))
            Divider()
            Button("Zoom In") { browserManager.zoomInCurrentTab() }
                .modifier(dynamicShortcut(.zoomIn))
                .disabled(page == nil)
            Button("Zoom Out") { browserManager.zoomOutCurrentTab() }
                .modifier(dynamicShortcut(.zoomOut))
                .disabled(page == nil)
            Button("Actual Size") { browserManager.resetZoomCurrentTab() }
                .modifier(dynamicShortcut(.actualSize))
                .disabled(page == nil)
            Divider()
            Menu("Appearance") {
                Picker("Appearance", selection: Binding(get: { browserManager.nookSettings?.appearanceMode ?? .system },
                                                        set: { browserManager.nookSettings?.appearanceMode = $0 })) {
                    Text("Automatic").tag(AppearanceMode.system)
                    Text("Light").tag(AppearanceMode.light)
                    Text("Dark").tag(AppearanceMode.dark)
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Divider()
                Button("Space Theme…") { browserManager.showSpaceSettings() }
                    .modifier(dynamicShortcut(.customizeSpaceGradient))
                    .disabled(window?.spaceID == nil)
                Button("Boost This Site…") { browserManager.boostCurrentSite() }
                    .disabled(page == nil)
            }
            Menu("Developer") {
                Button("Web Inspector") { browserManager.openWebInspector() }
                    .modifier(dynamicShortcut(.openDevTools))
                    .disabled(page == nil)
                if nookSettings.developerModeEnabled {
                    Button("Developer Panel") { browserManager.toggleDevPanel(.console) }
                        .modifier(dynamicShortcut(.openDevPanel))
                    Button("Pick Element") { browserManager.startElementPicker() }
                        .modifier(dynamicShortcut(.pickElement))
                        .disabled(page == nil)
                }
            }
        }
    }

    @CommandsBuilder private var tabsMenu: some Commands {
        CommandMenu("Tabs") {
            let noSpace = window?.spaceID == nil
            Button("New Tab") { window?.commandPalette?.open() }
                .modifier(dynamicShortcut(.newTab))
            Button("New Note") { browserManager.newNote() }
                .keyboardShortcut("n", modifiers: [.command, .control])
                .disabled(noSpace || window?.isIncognito == true)
            Button("New Folder…") { if let spaceID = window?.spaceID { browserManager.newFolder(in: spaceID) } }
                .keyboardShortcut("n", modifiers: [.command, .option, .shift])
                .disabled(noSpace || window?.isIncognito == true)
            Divider()
            Button("Close Tab") { shortcutManager.executeAction(.closeTab) }
                .modifier(dynamicShortcut(.closeTab))
                .disabled(window?.selectedItemID == nil)
            Button("Close Other Tabs") { closeOtherTabs() }
                .disabled(window?.selectedItemID == nil)
            Button("Reopen Closed Tab") { if let window { browserManager.tabs.reopenLastClosed(in: window) } }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Divider()
            Button("Next Tab") { shortcutManager.executeAction(.nextTab) }
                .modifier(dynamicShortcut(.nextTab))
            Button("Previous Tab") { shortcutManager.executeAction(.previousTab) }
                .modifier(dynamicShortcut(.previousTab))
            Menu("Go to Tab") {
                ForEach(Array([ShortcutAction.goToTab1, .goToTab2, .goToTab3, .goToTab4, .goToTab5, .goToTab6, .goToTab7, .goToTab8].enumerated()), id: \.offset) { index, action in
                    Button("Tab \(index + 1)") { shortcutManager.executeAction(action) }
                        .modifier(dynamicShortcut(action))
                }
                Button("Last Tab") { shortcutManager.executeAction(.goToLastTab) }
                    .modifier(dynamicShortcut(.goToLastTab))
            }
            .disabled(noSpace)
            Button("Search Tabs…") { window?.commandPalette?.open() }
            Button("Reveal Tab in Sidebar") { browserManager.revealSelectedTabInSidebar() }
                .disabled(window?.selectedItemID == nil)
            Divider()
            Button(browserManager.pinToggleIsPin == false ? "Unpin Tab" : "Pin Tab") { browserManager.togglePinCurrentTab() }
                .modifier(dynamicShortcut(.togglePinTab))
                .disabled(browserManager.pinToggleIsPin == nil)
            Button("Duplicate Tab") { shortcutManager.executeAction(.duplicateTab) }
                .modifier(dynamicShortcut(.duplicateTab))
                .disabled(window?.selectedItemID == nil)
            Button(page?.isAudioMuted == true ? "Unmute Site" : "Mute Site") { page?.toggleMute() }
                .modifier(dynamicShortcut(.muteUnmuteAudio))
                .disabled(page?.hasAudioContent != true)
            Menu("Move Tab to") {
                if let window, let selected = window.selectedItemID {
                    let current = browserManager.tabs.spaceID(of: selected)
                    ForEach(browserManager.tabs.spaces(visibleIn: window)) { space in
                        Button(space.name) { browserManager.tabs.move(selected, to: .tabs(spaceID: space.id), after: nil) }
                            .disabled(space.id == current)
                    }
                }
            }
            .disabled(window?.selectedItemID == nil || window?.isIncognito == true)
            Divider()
            Menu("Folders") {
                Button("Collapse All Folders") { if let spaceID = window?.spaceID { browserManager.tabs.setAllFolders(open: false, space: spaceID) } }
                Button("Expand All Folders") { if let spaceID = window?.spaceID { browserManager.tabs.setAllFolders(open: true, space: spaceID) } }
                    .modifier(dynamicShortcut(.expandAllFolders))
                Button(browserManager.isPinnedSectionCollapsed ? "Expand Pinned Tabs" : "Collapse Pinned Tabs") { browserManager.togglePinnedSection() }
                Divider()
                Button("Tidy Tabs") {
                    if let spaceID = window?.spaceID {
                        Task { await tabOrganizerManager.organizeTabs(in: spaceID, using: browserManager.tabs) }
                    }
                }
                .modifier(dynamicShortcut(.organizeTabs))
                .disabled(tabOrganizerManager.isOrganizing)
            }
            .disabled(noSpace)
            Divider()
            Button("Clear Today") { browserManager.clearToday() }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(noSpace)
            Button("Reset All Tabs in This Space") { browserManager.resetAllTabsInSpace() }
                .disabled(noSpace)
        }
    }

    /// The other tabs beside the selected one in its section; as the sidebar's own Close Other Tabs, folders stay.
    private func closeOtherTabs() {
        guard let selected = window?.selectedItemID, let item = browserManager.tabs.item(selected),
              case .tabs = browserManager.tabs.section(of: selected) else { return }
        browserManager.tabs.children(of: item.parent).filter { !$0.isFolder && $0.id != selected }.map(\.id).forEach(browserManager.tabs.remove)
    }

    @CommandsBuilder private var historyMenu: some Commands {
        // FORK: Arc's Archive menu, named History as other browsers do.
        CommandMenu("History") {
            Button("Back") { shortcutManager.executeAction(.goBack) }
                .modifier(dynamicShortcut(.goBack))
                .disabled(page?.canGoBack != true)
            Button("Forward") { shortcutManager.executeAction(.goForward) }
                .modifier(dynamicShortcut(.goForward))
                .disabled(page?.canGoForward != true)
            Divider()
            Button("Show History") { shortcutManager.executeAction(.viewHistory) }
                .modifier(dynamicShortcut(.viewHistory))
            Button("Show Archive…") { browserManager.openLibrary(.archive) }
            Divider()
            Button("Clear Browsing History…") { browserManager.historyManager.clearHistory() }
            Button("Clear Archive…") { browserManager.confirmClearArchive() }
                .disabled(browserManager.tabs.archive.entries.isEmpty || ProfileLock.shared.anyLocked)
        }
    }

    @CommandsBuilder private var spacesMenu: some Commands {
        CommandMenu("Spaces") {
            Button("New Space…") {
                guard let window, !window.isIncognito else { return }
                withAnimation(NookDesign.Motion.standard) {
                    window.isSidebarMenuVisible = false
                    window.spaceDraftTheme = .randomPreset()
                }
            }
            .disabled(window?.isIncognito != false)
            Button("Edit Theme…") { browserManager.showSpaceSettings() }
                .disabled(window?.spaceID == nil)
            Button("Manage Spaces…") { browserManager.openLibrary(.spaces) }
            Divider()
            Button("Next Space") { if let window { browserManager.tabs.selectNextSpace(in: window) } }
                .modifier(dynamicShortcut(.nextSpace))
            Button("Previous Space") { if let window { browserManager.tabs.selectPreviousSpace(in: window) } }
                .modifier(dynamicShortcut(.previousSpace))
            if let window {
                ForEach(Array(browserManager.tabs.userSpaces(for: window).enumerated()), id: \.element.id) { index, space in
                    Toggle(space.name, isOn: Binding(get: { space.id == window.spaceID }, set: { _ in browserManager.tabs.selectSpace(at: index, in: window) }))
                        .modifier(spaceShortcut(index))
                }
            }
            Divider()
            Menu("Share") {
                Button("Share Space…") { browserManager.shareSpace() }
                    .disabled(window?.spaceID == nil)
                Button("Export Space…") { browserManager.exportSpace() }
                    .disabled(window?.spaceID == nil)
                Button("Open Shared Space…") { browserManager.openSharedSpacePanel() }
            }
            // FORK: Arc's Change Profile; the space's pages reload on the chosen profile's logins.
            Menu("Change Profile") {
                let current = window?.spaceID.flatMap { browserManager.tabs.profile(forSpace: $0)?.id }
                ForEach(browserManager.tabs.openProfiles) { profile in
                    Toggle(profile.name, isOn: Binding(get: { profile.id == current }, set: { _ in browserManager.changeProfile(to: profile) }))
                }
                Divider()
                Button("New Profile…") { browserManager.changeProfile(to: nil) }
            }
            .disabled(window?.spaceID == nil || window?.isIncognito == true)
            Menu("Tabs from Other Macs") {
                let sync = SyncCoordinator.forProfile(window.flatMap { browserManager.tabs.profileID(of: $0) })
                if !sync.isEnabled || !sync.sharesOpenTabs {
                    Button("Turn On Sharing in Settings…") { browserManager.openSettings(tab: .general) }
                } else if sync.otherMacsTabs.isEmpty {
                    Text("No other Mac is sharing tabs yet")
                } else {
                    ForEach(sync.otherMacsTabs) { mac in
                        Menu(mac.deviceName) {
                            ForEach(mac.tabs) { tab in
                                Button(tab.title.isEmpty ? tab.url : tab.title) {
                                    if let url = URL(string: tab.url), let window { _ = browserManager.tabs.open(url: url, in: window, placement: .newTab) }
                                }
                            }
                        }
                    }
                }
            }
            Menu("Easels") {
                Button("New Easel") { EaselManager.shared.newEasel() }
                if !easels.easels.isEmpty {
                    Divider()
                    ForEach(easels.easels) { easel in
                        Button(easel.name.isEmpty ? "Untitled Easel" : easel.name) { EaselManager.shared.open(easel.id) }
                    }
                    Divider()
                    Menu("Add This Page to Easel") {
                        ForEach(easels.easels) { easel in
                            Button(easel.name.isEmpty ? "Untitled Easel" : easel.name) { EaselManager.shared.addCurrentPage(to: easel.id) }
                        }
                    }
                    .disabled(EaselManager.shared.currentPage() == nil)
                    Menu("Delete Easel") {
                        ForEach(easels.easels) { easel in
                            Button(easel.name.isEmpty ? "Untitled Easel" : easel.name, role: .destructive) { EaselManager.shared.delete(easel.id) }
                        }
                    }
                }
            }
            Divider()
            Menu("Ask Vega") {
                Button("Summarize Open Tabs") { browserManager.askVega("Summarize my open tabs.", task: .summarizeTabs) }
                    .disabled(window?.spaceID == nil)
                Button("Browse the Web for Me…") { browserManager.askVega(nil, task: .browse) }
            }
            .disabled(nookSettings.showAIAssistant == false)
        }
    }

    @CommandsBuilder private var privacyMenu: some Commands {
        CommandMenu("Privacy") {
            Button("Privacy Report") { browserManager.showPrivacyReport() }
            Button("Site Controls") { browserManager.toggleExtensionLibrary() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Notifications…") { browserManager.openSettings(tab: .privacy) }
            Divider()
            Menu("Clear Cookies") {
                Button("For This Site") { browserManager.clearCurrentPageCookies() }
                    .disabled(page?.url.host == nil)
                Button("Expired Cookies") { browserManager.clearExpiredCookies() }
                Button("High-Risk Cookies") { browserManager.clearHighRiskCookies() }
                Divider()
                Button("All Cookies") { browserManager.clearAllCookies() }
            }
            Menu("Clear Cache") {
                Button("For This Site") { browserManager.clearCurrentPageCache() }
                    .disabled(page?.url.host == nil)
                Button("Disk Cache") { browserManager.clearDiskCache() }
                Button("Memory Cache") { browserManager.clearMemoryCache() }
                Button("Site Storage") { browserManager.clearSiteStorage() }
                Button("Favicon Cache") { browserManager.clearFaviconCache() }
                Divider()
                Button("All Cache") { browserManager.clearAllCache() }
            }
            Divider()
            Button("Clear All Website Data") {
                Task {
                    // Tabs use one store per space; Peek and the base config have used the default.
                    let tabs = browserManager.tabs
                    let dataStores: [WKWebsiteDataStore] = tabs.openSpaces.compactMap { tabs.profile(forSpace: $0.id)?.dataStore }
                        + [WKWebsiteDataStore.default()]
                    for dataStore in dataStores {
                        await dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
                    }
                    await ChromiumEngine.shared.forget(sites: nil)
                }
            }
        }
    }

    @CommandsBuilder private var extensionsMenu: some Commands {
        CommandMenu("Extensions") {
            Button("Install Extension…") { browserManager.showExtensionInstallDialog() }
                .modifier(dynamicShortcut(.installExtension))
            Button("Manage Extensions…") {
                SettingsNavigation.shared.currentSettingsTab = .extensions
                openSettings()
            }
            Divider()
            Button("Chrome Web Store") { page?.load(URL(string: "https://chromewebstore.google.com")!) }
                .disabled(page == nil)
            #if DEBUG
            Divider()
            Button("Open Popup Console") { browserManager.extensionManager(for: nil)?.showPopupConsole() }
            #endif
        }
    }

    @CommandsBuilder private var windowAndHelp: some Commands {
        // FORK: Arc's Window items.
        CommandGroup(before: .windowArrangement) {
            Button("Merge All Windows") { browserManager.mergeAllWindows() }
                .disabled(!browserManager.canMergeWindows)
            Button(browserManager.isActiveWindowOnTop ? "Don't Stay on Top" : "Stay on Top") { browserManager.toggleStayOnTop() }
                .disabled(window == nil)
            Divider()
            Menu("Library") {
                Button("History") { browserManager.openLibrary(.history) }
                Button("Media") { browserManager.openLibrary(.media) }
                Button("Easels") { browserManager.openLibrary(.easels) }
                Button("Downloads") { shortcutManager.executeAction(.viewDownloads) }
                    .modifier(dynamicShortcut(.viewDownloads))
            }
            Button("Task Manager") { browserManager.showTaskManager() }
                .keyboardShortcut(.escape, modifiers: [.option, .command])
            Divider()
        }
        CommandGroup(after: .help) {
            Button("Feature Tour") { browserManager.showFeatureTour() }
            Button("Keyboard Shortcuts") { browserManager.openSettings(tab: .shortcuts) }
        }
    }
}

// MARK: - Dynamic Shortcut Modifier

/// View modifier that conditionally applies a keyboard shortcut based on user preferences
struct DynamicShortcutModifier: ViewModifier {
    let keyEquivalent: KeyEquivalent?
    let modifiers: EventModifiers

    func body(content: Content) -> some View {
        if let keyEquivalent = keyEquivalent {
            content.keyboardShortcut(keyEquivalent, modifiers: modifiers)
        } else {
            content
        }
    }
}
