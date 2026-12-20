// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserManager+NookWeb.swift
//  Nook
//
//  What NookWeb asks of its host. The tab model and its live pages reach every AppKit-only
//  manager (web view pool, downloads, Peek, zoom, PiP, extensions, native panels) through
//  these four protocols and nothing else.
//

import AppKit
import NookUI
import Combine
import WebKit
import NookWeb
import NookSettings

// MARK: - WebViewProvider

extension BrowserManager: WebViewProvider {
    func makeWebView(configuration: WKWebViewConfiguration) -> WKWebView {
        FocusableWKWebView(frame: .zero, configuration: configuration)
    }

    func webView(for itemID: UUID, in windowID: UUID) -> WKWebView? {
        webViewCoordinator?.getWebView(for: itemID, in: windowID)
    }

    func allWebViews(for itemID: UUID) -> [WKWebView] {
        webViewCoordinator?.getAllWebViews(for: itemID) ?? []
    }

    /// Every unload comes through here, so a sidebar showing the page lets go of it first.
    func releaseWebViews(for session: PageSession) {
        exitSidebarPiP(showing: session.itemID)
        webViewCoordinator?.removeAllWebViews(for: session)
    }

    func removeFromContainers(_ webView: WKWebView) {
        webViewCoordinator?.removeWebViewFromContainers(webView)
    }
}

// MARK: - PageSessionDelegate

extension BrowserManager: PageSessionDelegate {
    func navigateAcrossWindows(_ itemID: UUID, to url: URL) {
        navigateTabAcrossWindows(itemID, to: url)
    }

    func addDownload(_ download: WKDownload, originalURL: URL, suggestedFilename: String) {
        _ = downloadManager.addDownload(
            download, originalURL: originalURL, suggestedFilename: suggestedFilename,
            origin: DownloadOrigin(session: (download.webView as? FocusableWKWebView)?.owningSession))
    }

    func saveFile(_ data: Data, suggestedFilename: String, originalURL: URL, from webView: WKWebView) {
        let window = webView.window
        let origin = DownloadOrigin(session: (webView as? FocusableWKWebView)?.owningSession)
        let write: (URL?) -> Void = { [weak self] destination in
            guard let self else { return }
            if self.downloadManager.saveCompletedFile(data, suggestedFilename: suggestedFilename, originalURL: originalURL,
                                                      from: window, origin: origin, to: destination) == nil {
                Self.saveFailed("Couldn't save the file", nil)
            }
        }
        // "Ask where to save" covers these saves too (the PDF viewer's Save), not only network downloads.
        guard DownloadLocation.asksEachTime else { return write(nil) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = DownloadManager.sanitizedFilename(suggestedFilename)
        panel.directoryURL = DownloadLocation.folder
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let chosen: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK, let url = panel.url { write(url) }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: chosen) } else { panel.begin(completionHandler: chosen) }
    }

    func toggleFullScreen(for webView: WKWebView) -> Bool {
        guard let window = webView.window else { return false }
        DispatchQueue.main.async { window.toggleFullScreen(nil) }
        return true
    }

    func presentPeek(url: URL, from session: PageSession) {
        peekManager.presentExternalURL(url, from: session)
    }

    func presentPopupWindow(_ session: PageSession) {
        peekManager.present(session)
    }

    func handleAuthenticationChallenge(
        _ challenge: URLAuthenticationChallenge,
        for session: PageSession,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) -> Bool {
        authenticationManager.handleAuthenticationChallenge(
            challenge, for: session, completionHandler: completionHandler)
    }

    func loadZoom(into webView: WKWebView) { restoreZoom(on: webView) }

    func keepLoaded(_ session: PageSession) { compositorManager.load(session) }

    func setMuteState(_ muted: Bool, for itemID: UUID) {
        setMuteState(muted, for: itemID, originatingWindowId: windowRegistry?.activeWindow?.id)
    }

    func requestPictureInPicture(for session: PageSession, webView: WKWebView?) {
        PiPManager.shared.requestPiP(for: session, webView: webView)
    }

    func configureShortcutDetection(in webView: WKWebView) {
        keyboardShortcutManager?.websiteShortcutDetector.configure(webView: webView)
    }

    func shortcutDetectorDidNavigate(to url: URL) {
        keyboardShortcutManager?.websiteShortcutDetector.updateCurrentURL(url)
    }

    func updateDetectedShortcuts(for url: String, shortcuts: Set<String>) {
        keyboardShortcutManager?.websiteShortcutDetector.updateJSDetectedShortcuts(
            for: url, shortcuts: shortcuts)
    }

    func installWebStoreScript(in webView: WKWebView) -> AnyObject? {
        guard let url = webView.url, WebStoreScriptHandler.store(for: url) != nil,
              let script = BrowserConfiguration.webStoreInjectorScript()
        else { return nil }
        let controller = webView.configuration.userContentController
        let world = WebStoreScriptHandler.contentWorld
        controller.removeScriptMessageHandler(forName: WebStoreScriptHandler.handlerName, contentWorld: world)
        let handler = WebStoreScriptHandler(browserManager: self)
        controller.add(handler, contentWorld: world, name: WebStoreScriptHandler.handlerName)
        webView.evaluateJavaScript(script.source, in: nil, in: world, completionHandler: nil)
        return handler
    }

    func removeWebStoreHandler(from controller: WKUserContentController) {
        controller.removeScriptMessageHandler(
            forName: WebStoreScriptHandler.handlerName, contentWorld: WebStoreScriptHandler.contentWorld)
    }
}

// MARK: - TabEventObserver

extension BrowserManager: TabEventObserver {
    func tabOpened(_ session: PageSession) {
        ExtensionSetRegistry.shared.closeStrayTabs()
        ExtensionSetRegistry.shared.manager(for: session)?.notifyTabOpened(session)
    }

    func tabActivated(new session: PageSession, previous: PageSession?) {
        zoomManager.showZoomLevel(for: session)
        let extensions = ExtensionSetRegistry.shared.manager(for: session)
        extensions?.notifyTabActivated(new: session, previous: previous)
        // The tab left behind belongs to another set: that set sees it deselected.
        if let previous, let old = ExtensionSetRegistry.shared.manager(for: previous), old !== extensions {
            old.notifyTabDeselected(previous)
        }
        // Private pages report activation for extensions and the zoom readout only.
        guard !session.isPrivate else { return }
        // The loaded-page budget was only ever reached from startup warming and split view, so
        // opening tabs by hand never checked it and no cap could bind.
        compositorManager.pageActivated(session.itemID)
        updateSidebarPiP(new: session, previous: previous)
    }

    func tabClosed(itemID: UUID) {
        lookupManager.tabClosed(itemID)
        ExtensionSetRegistry.shared.loadedManagers.forEach { $0.notifyTabClosed(itemID: itemID) }
        compositorManager.forget(itemID)
        exitSidebarPiP(showing: itemID)
    }

    func tabMoved(itemID: UUID, from oldIndex: Int?, in oldWindow: BrowserWindowState?, pinnedChanged: Bool) {
        ExtensionSetRegistry.shared.closeStrayTabs()
        for manager in ExtensionSetRegistry.shared.loadedManagers {
            manager.notifyTabMoved(itemID: itemID, from: oldIndex, in: oldWindow, pinnedChanged: pinnedChanged)
        }
    }

    func tabPropertiesChanged(_ session: PageSession, properties: WKWebExtension.TabChangedProperties) {
        ExtensionSetRegistry.shared.manager(for: session)?.notifyTabPropertiesChanged(session, properties: properties)
    }

    func sameDocumentNavigation(_ session: PageSession, from old: URL) {
        ExtensionSetRegistry.shared.manager(for: session)?.notifySameDocumentNavigation(session, from: old)
    }

    func grantAccess(to url: URL, for session: PageSession) {
        ExtensionSetRegistry.shared.manager(for: session)?.grantExtensionAccessToURL(url, private: session.isPrivate)
    }

    func wakeBackgroundWorkers(for session: PageSession) {
        ExtensionSetRegistry.shared.manager(for: session)?.wakeBackgroundWorkers()
    }

    /// Leaving a playing video moves it into the sidebar panel; coming back puts it inline again.
    /// Runs before the compositor refreshes, so the outgoing web view is still mounted.
    private func updateSidebarPiP(new session: PageSession, previous: PageSession?) {
        let windows = Array(windowRegistry?.windows.values ?? [:].values)
        // The window that made the selection: a script or background window is not the key one.
        let active = windowRegistry?.activeWindow
        guard let windowState = active?.selectedItemID == session.itemID ? active
            : windows.first(where: { $0.selectedItemID == session.itemID })
        else { return }
        // Coming back to a tab brings its video home, from any window's sidebar or from the
        // system window Nook opened for it.
        exitSidebarPiP(showing: session.itemID)
        PiPManager.shared.leaveAutomatic(session)
        (session.chromium as? ChromiumTabPage)?.returnToCall()

        // A call in Chromium: the meeting site's own window, with its own buttons, as in Chrome.
        if let previous, let page = previous.chromium as? ChromiumTabPage {
            guard let host = previous.url.host, !previous.isPrivate, !tabs.isVisibleInAnyWindow(previous.itemID) else { return }
            let choice = SitePreferences.shared.prefs(for: host).autoPiP
            if choice == true || choice == nil && CallWindowAsk.allowedThisTime.contains(host) {
                page.leaveCall()
            } else if choice == nil, Calls.isMeetingSite(previous.url) {
                Task {
                    guard await page.offersCallWindow(), !tabs.isVisibleInAnyWindow(previous.itemID) else { return }
                    CallWindowAsk.show(host: host, page: page.id, on: windowState.window?.screen) { page.leaveCall() }
                }
            }
            return
        }

        // FORK: the site's own choice wins over the setting.
        guard (SitePreferences.shared.prefs(for: previous?.url.host).autoPiP ?? nookSettings?.autoPictureInPicture) == true,
            // A call stays in its tab: its floating window is off until it works well.
            let previous, previous.isPlayingVideoWithSound, !Calls.isCall(previous),
            !previous.isPrivate, !previous.hasPiPActive,
            // Another window or the other split pane may still be showing it.
            !tabs.isVisibleInAnyWindow(previous.itemID),
            SidebarPiPController.allowsAutomatic(previous.url),
            // A video already in picture-in-picture keeps it, and so does one playing in its tab.
            !windows.contains(where: { $0.sidebarPiPController?.isShowing == true }),
            !tabs.sessions.contains(where: {
                $0 !== previous && $0 !== session && ($0.hasPiPActive || $0.isPlayingVideoWithSound)
            })
        else { return }

        guard let webView = getWebView(for: previous.itemID, in: windowState.id) ?? previous.assignedWebView
        else { return }

        // Vega's player, which floats where there is no sidebar to dock in; the system's window only where it cannot.
        guard let controller = windowState.sidebarPiPController else {
            return PiPManager.shared.enterAutomatically(previous, webView: webView, screened: true)
        }
        controller.enter(session: previous, webView: webView, automatic: true) {
            PiPManager.shared.enterAutomatically(previous, webView: webView, screened: true)
        }
    }

    /// Ends any window's sidebar picture-in-picture of `itemID`.
    func exitSidebarPiP(showing itemID: UUID) {
        for window in windowRegistry?.windows.values ?? [:].values {
            window.sidebarPiPController?.exitIfShowing(itemID)
        }
    }

    /// A hidden sidebar has nowhere to dock, so a docked video floats.
    func sidebarPiPSidebarHidden(in windowState: BrowserWindowState) {
        guard let controller = windowState.sidebarPiPController, controller.isDocked else { return }
        controller.popOut()
    }

    /// The video follows the focused window, docked or floating, so its drop zone is always here.
    func moveSidebarPiP(to windowState: BrowserWindowState) {
        guard !windowState.isIncognito, let target = windowState.sidebarPiPController, !target.isShowing,
            let source = windowRegistry?.windows.values.compactMap(\.sidebarPiPController)
                .first(where: { $0 !== target && $0.isShowing }),
            source.session?.isPrivate == false, source.isReady,
            source.isFloating || windowState.isSidebarVisible
        else { return }
        target.adopt(from: source)
    }

    /// A closing window takes its pages' views with it, so no controller may keep showing one.
    func sidebarPiPWindowClosing(_ windowId: UUID) {
        for window in windowRegistry?.windows.values ?? [:].values {
            guard let controller = window.sidebarPiPController, let itemID = controller.itemID,
                window.id == windowId || getWebView(for: itemID, in: windowId) != nil
            else { continue }
            controller.exit()
        }
    }

    func nativeController(for session: PageSession) -> WKWebExtensionController? {
        ExtensionSetRegistry.shared.manager(for: session)?.nativeController
    }

    func baseConfiguration(for session: PageSession) -> WKWebViewConfiguration? {
        ExtensionSetRegistry.shared.manager(for: session)?.baseWebViewConfiguration
    }

    func diagnose(for webView: WKWebView, url: URL) {
        #if DEBUG
        ExtensionSetRegistry.shared.loadedManagers.forEach { $0.diagnoseExtensionState(for: webView, url: url) }
        #endif
    }
}

// MARK: - AlertPresenter

extension BrowserManager: AlertPresenter {
    /// A page dialog named for the frame that asked, so an iframe cannot speak as the site
    /// around it. `suppressible` adds the checkbox that ends an endless run of them.
    private func pageDialog(host: String, fallbackTitle: String, message: String, suppressible: Bool) -> VegaAlert {
        let alert = VegaAlert()
        alert.messageText = host.isEmpty ? fallbackTitle : "\(host) says"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if suppressible {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Don't allow more dialogs from this page"
        }
        return alert
    }

    func presentAlert(
        message: String, host: String, over view: NSView,
        onSuppress: (() -> Void)?, completion: @escaping () -> Void
    ) {
        let alert = pageDialog(
            host: host, fallbackTitle: "JavaScript Alert", message: message, suppressible: onSuppress != nil)
        guard let window = view.window else { return completion() }
        alert.beginSheetModal(for: window) { _ in
            if alert.suppressionButton?.state == .on { onSuppress?() }
            completion()
        }
    }

    func presentConfirm(
        message: String, host: String, over view: NSView,
        onSuppress: (() -> Void)?, completion: @escaping (Bool) -> Void
    ) {
        let alert = pageDialog(
            host: host, fallbackTitle: "JavaScript Confirm", message: message, suppressible: onSuppress != nil)
        alert.addButton(withTitle: "Cancel")
        guard let window = view.window else { return completion(false) }
        alert.beginSheetModal(for: window) {
            if alert.suppressionButton?.state == .on { onSuppress?() }
            completion($0 == .alertFirstButtonReturn)
        }
    }

    func presentAppOpen(message: String, host: String, over view: NSView, completion: @escaping (AppOpenAnswer) -> Void) {
        let alert = pageDialog(host: host, fallbackTitle: "Open Another App", message: message, suppressible: false)
        alert.buttons.first?.title = "Open"
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Never for This Site")
        guard let window = view.window else { return completion(.cancel) }
        alert.beginSheetModal(for: window) {
            completion($0 == .alertFirstButtonReturn ? .open : $0 == .alertThirdButtonReturn ? .never : .cancel)
        }
    }

    func presentQuestion(
        _ question: String, detail: String, allowTitle: String, denyTitle: String, over view: NSView,
        completion: @escaping (Bool) -> Void
    ) {
        let alert = VegaAlert()
        alert.messageText = question
        alert.informativeText = detail
        alert.addButton(withTitle: allowTitle)
        alert.addButton(withTitle: denyTitle)
        guard let window = view.window else { return completion(false) }
        alert.beginSheetModal(for: window) { completion($0 == .alertFirstButtonReturn) }
    }

    func presentPrompt(
        prompt: String, defaultText: String?, host: String, over view: NSView,
        onSuppress: (() -> Void)?, completion: @escaping (String?) -> Void
    ) {
        let alert = pageDialog(
            host: host, fallbackTitle: "JavaScript Prompt", message: prompt, suppressible: onSuppress != nil)
        alert.addButton(withTitle: "Cancel")
        let textField = VegaDialogField(frame: NSRect(x: 0, y: 0, width: 328, height: 32))
        textField.stringValue = defaultText ?? ""
        alert.accessoryView = textField
        guard let window = view.window else { return completion(nil) }
        alert.beginSheetModal(for: window) {
            if alert.suppressionButton?.state == .on { onSuppress?() }
            completion($0 == .alertFirstButtonReturn ? textField.stringValue : nil)
        }
    }

    func presentOpenPanel(
        allowsMultipleSelection: Bool, allowsDirectories: Bool, over view: NSView,
        completion: @escaping ([URL]?) -> Void
    ) {
        let openPanel = NSOpenPanel()
        openPanel.allowsMultipleSelection = allowsMultipleSelection
        openPanel.canChooseDirectories = allowsDirectories
        openPanel.canChooseFiles = true
        openPanel.resolvesAliases = true
        openPanel.title = "Choose File"
        openPanel.prompt = "Choose"
        DispatchQueue.main.async {
            let finish: (NSApplication.ModalResponse) -> Void = { response in
                completion(response == .OK ? openPanel.urls : nil)
            }
            if let window = view.window {
                openPanel.beginSheetModal(for: window, completionHandler: finish)
            } else {
                openPanel.begin(completionHandler: finish)
            }
        }
    }
}
