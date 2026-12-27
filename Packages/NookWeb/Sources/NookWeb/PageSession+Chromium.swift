// Licensed under GPL-3.0. See LICENSE.

import Foundation
import NookSettings
import NookTweaks
import WebKit
#if os(macOS)
import AppKit
#endif

/// A page Vega's Chromium engine shows instead of WebKit (docs/CHROMIUM-PLAN.md). The app provides it.
@MainActor
public protocol ChromiumPage: AnyObject {
    func load(_ url: URL)
    func goBack()
    func goForward()
    /// Goes to a page of its own history.
    func go(to page: ChromiumHistory.Page)
    /// Loads `url` as the only page of its history.
    func startAfresh(at url: URL)
    func reload()
    func stop()
    func close()
    func hardReload()
    /// Gives WebKit's store what this page's sign-in became, and the reverse.
    func shareCookies() async
    /// Chromium's DevTools, inspecting the element at `point` (from the page's top left) when given.
    func showDevTools(at point: CGPoint?)
    func print()
    /// The page's zoom, 1 at 100%.
    var zoom: Double { get set }
    /// Highlights `text` (nil: the next match of the last search) and answers the matches and the current one.
    func find(_ text: String?, backward: Bool, completion: @escaping PageSession.FindCompletion)
    func stopFinding()
    /// Runs `expression` in the main frame's isolated world `world` and answers its value, nil on failure.
    func evaluate(_ expression: String, world: String) async -> Any?
    /// Runs Vega's `expression` in the main frame's page world (its notification script's news), answering nothing.
    func runInPage(_ expression: String)
    var pageView: NSView { get }
    /// The page has the camera or microphone now.
    var isCapturing: Bool { get }
    /// Pauses what plays, in its frames too.
    func pauseMedia()
    /// An area of the page, in the view's points, or of the whole page in the page's own from its top left.
    func picture(of area: CGRect, wholePage: Bool) async -> NSImage?
    /// The page as it shows. Unlike an area's picture it leaves the page on screen alone.
    func pictureAsShown() async -> NSImage?
    func setMuted(_ muted: Bool)
    /// The page as a PDF file; false when it could not be made.
    func savePDF(to file: URL) async -> Bool
    /// As a download of the page's own.
    func download(_ url: URL)
}

extension PageSession {
    /// Set by the app: the Chromium page that takes a main-frame load of this address, or nil to keep it in WebKit.
    @MainActor public static var chromiumRoute: ((PageSession, URL) -> ChromiumPage?)?

    /// Set by the app: Google showed its cookie error page instead of this address.
    @MainActor public static var googleRefusedCookies: ((PageSession, URL) -> Void)?
    public static func isGoogleCookieError(_ url: URL) -> Bool { url.host() == "accounts.google.com" && url.path() == "/CookieMismatch" }

    /// True when the load went to Chromium. WebKit's page stays as it was (loading another would overwrite the
    /// tab's address) but stops and stays silent.
    func routeToChromium(_ url: URL) -> Bool {
        guard chromium == nil, !isAgentPage, !isQuiet, let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let page = Self.chromiumRoute?(self, url) else { return false }
        chromium = page
        chromiumHistory = historyForChromium(at: url)
        load(url)
        controller?.refreshWindows(showing: itemID)  // The window swaps WebKit's view for Chromium's.
        for view in ownWebViews {
            view.stopLoading()
            view.pauseAllMediaPlayback(completionHandler: nil)
            view.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        }
        // The page itself ends once WebKit has its answer to this load. Else it runs on unseen: Gmail's went on renewing the
        // sign-in both engines share, against Chromium's. WebKit suspends a page out of sight only after minutes, and its own
        // _suspendPage makes every later call to the view throw.
        DispatchQueue.main.async { [weak self] in
            guard let self, chromium != nil else { return }
            for view in ownWebViews {
                view.navigationDelegate = nil  // What the blank page does is not the tab's news.
                // At its own address, so Back and Forward stay as they are. WebKit may show it again from memory on Back.
                guard let page = view.backForwardList.currentItem?.url else { continue }
                view.loadSimulatedRequest(URLRequest(url: page),
                                          responseHTML: "<script>onpageshow = e => { if (e.persisted) location.reload() }</script>")
            }
        }
        return true
    }

    /// What was behind and ahead when the tab went to sleep in Chromium, else in the WebKit page Chromium takes over from.
    private func historyForChromium(at url: URL) -> ChromiumHistory {
        guard let list = primaryWebView?.backForwardList, let shown = list.currentItem else {
            defer { savedHistory = nil }
            return savedHistory as? ChromiumHistory ?? ChromiumHistory()
        }
        // Files and extensions' pages are WebKit's alone.
        let pages = { (items: [WKBackForwardListItem]) in
            items.filter { ["http", "https"].contains($0.url.scheme?.lowercased()) }.map { ChromiumHistory.Page(id: 0, url: $0.url, title: $0.title ?? "") }
        }
        let back = Array(list.backList.reversed())
        // The same page in the other engine, or one opened from it.
        return shown.url == url ? ChromiumHistory(back: pages(back), forward: pages(list.forwardList)) : ChromiumHistory(back: pages([shown] + back))
    }

    /// Chromium's list of its own pages.
    public func chromiumMoved(_ pages: [ChromiumHistory.Page], current: Int) {
        chromiumHistory.update(pages, current: current)
        canGoBack = !chromiumHistory.back.isEmpty
        canGoForward = !chromiumHistory.forward.isEmpty
    }

    /// Goes to a page of `chromiumHistory`.
    public func go(to page: ChromiumHistory.Page) {
        guard page.isEarlier else { chromium?.go(to: page); return }
        guard let chromium, let url = page.url else { return }
        chromiumHistory.open(page)
        chromium.startAfresh(at: url)
    }

    /// Every WebKit view of this page: each window has its own.
    var ownWebViews: [WKWebView] {
        var views = controller?.webViews?.allWebViews(for: itemID) ?? []
        if let primary = primaryWebView, !views.contains(where: { $0 === primary }) { views.append(primary) }
        return views
    }

    /// A main frame began loading: an error page Nook put up goes, and dialogs count afresh.
    /// `notToStore`: the page asked browsers to keep nothing of it.
    public func chromiumLoadStarted(notToStore: Bool) {
        pageAskedNotToStore = notToStore
        visitIsNew = true
        navigationRewrites = 0
        linkPreview = nil
        isReaderActive = false
        holdsChosenFiles = false
        framesWithUnsentText = []
        loadError = nil
        resetTranslation()
        jsDialogCount = 0
        jsDialogsSuppressed = false
    }

    /// What a Chromium page asking for the camera or microphone gets without asking: the site's saved answer, as for
    /// WebKit (never for a page nobody sees, and no prompt for an agent page). Nil: ask the person.
    public func chromiumCaptureDecision(camera: Bool, microphone: Bool, host: String) -> Bool? {
        if isQuiet { return false }
        let needed = (camera ? [SitePermission.camera] : []) + (microphone ? [.microphone] : [])
        guard !needed.isEmpty, let settings = controller?.settings else { return false }
        let policies = needed.map { settings.permission($0, for: host) }
        if policies.contains(.block) || (isAgentPage && !policies.allSatisfy({ $0 == .allow })) { return false }
        return policies.allSatisfy({ $0 == .allow }) ? true : nil
    }

    /// Allowed in Vega's dialog: kept for the site, as for WebKit. A refusal is not, so it can be asked again.
    public func chromiumCaptureAllowed(camera: Bool, microphone: Bool, host: String) {
        guard !isPrivate, let settings = controller?.settings else { return }
        for permission in (camera ? [SitePermission.camera] : []) + (microphone ? [.microphone] : []) where settings.permission(permission, for: host) == .ask {
            settings.setPermission(permission, to: .allow, for: host)
        }
    }

    /// A main-frame load finished: offer translation, as for WebKit.
    public func chromiumLoadFinished() {
        offerTranslationIfNeeded()
        // A page that moves on by itself loads too, without being a new visit, as in WebKit.
        if visitIsNew, loadError == nil {
            visitIsNew = false
            recordVisit(url, title: title)
            schedulePageTextCapture(in: nil, sameDocument: false)
        }
        Task { [url] in await fetchAndSetFavicon(for: url) }
        // Once it has drawn, and once a page that builds itself has its colours.
        for delay in [0.3, 2.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.sampleChromiumColors() }
        }
        guard let settings = controller?.settings else { return }
        showBoosts(settings: settings)
        let url = url
        Task {
            for script in await BoostTweaks.scripts(for: url, settings: settings) where self.url == url {
                _ = try? await ShownPage(self)?.callAsyncJavaScript(script, arguments: [:], in: BoostTweaks.scriptWorld)
            }
        }
    }

    /// A Chromium page's new address: its Boosts, before it has drawn much. WebKit asks for them from its document start.
    public func chromiumCommitted() {
        // A Short reached inside YouTube, which loads no page.
        if controller?.settings.youTubeHideShorts == true, let watch = youTubeShortsWatchURL(url) { chromium?.load(watch); return }
        controller?.pageCommitted(itemID: itemID, url: url)
        controller?.tabEvents?.tabPropertiesChanged(self, properties: [.URL])
        if !visitIsNew { schedulePageTextCapture(in: nil, sameDocument: true) }
        if let settings = controller?.settings, !settings.boosts.isEmpty { showBoosts(settings: settings) }
    }

    /// A new title. A site that counts in its icon (Gmail) changes both together.
    public func chromiumTitled(_ title: String) {
        updateTitle(title)
        if loadingState == .didFinish { Task { [url] in _ = await fetchFaviconFromDOM(for: url, live: true) } }
    }

    public func chromiumReader(open: Bool) { isReaderActive = open }

    /// A page's frame has writing not yet sent, or no longer.
    public func chromiumUnsent(in frame: String, _ dirty: Bool) {
        if dirty { framesWithUnsentText.insert(frame) } else { framesWithUnsentText.remove(frame) }
    }

    /// What the page paints at its top, its top right and beside its scroll bar, for the bar over it and the ground behind it.
    func sampleChromiumColors() {
        guard let chromium, loadingState == .didFinish, loadError == nil, chromium.pageView.window != nil else { return }
        let size = chromium.pageView.bounds.size
        guard size.width > 40, size.height > 40 else { return }
        Task {
            guard let picture = await chromium.pictureAsShown()?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let scale = CGFloat(picture.width) / size.width
            let color = { (x: CGFloat, y: CGFloat) in
                picture.cropping(to: CGRect(x: floor(x * scale), y: floor(y * scale), width: 1, height: 1))
                    .flatMap { NSImage(cgImage: $0, size: NSSize(width: 1, height: 1)).singlePixelColor }
            }
            if let color = color(size.width / 2, 2) { pageBackgroundColor = color }
            if let color = color(size.width - 1, 0) { topBarBackgroundColor = color }
            if let color = color(size.width - 20, size.height - 20) { gutterColor = color }
        }
    }

    /// The page's Boosts as saved, or with an unsaved edit.
    public func showBoosts(settings: NookSettingsService, draft: Boost? = nil) {
        let script = BoostTweaks.previewScript(for: url, settings: settings, draft: draft)
        Task { try? await ShownPage(self)?.evaluateJavaScript(script, in: BoostTweaks.styleWorld) }
    }

    /// A main-frame load failed: Vega's error page, as for WebKit. `code` and `name` are Chromium's net error.
    public func chromiumLoadFailed(code: Int, name: String, url: URL) {
        // Chromium's own warning before a page without HTTPS, which Vega shows as a question.
        if code == -20, url.scheme == "http", controller?.settings.warnBeforeHTTP == true { return }
        let mapped: Int
        switch code {
        case -106: mapped = NSURLErrorNotConnectedToInternet
        case -105, -137: mapped = NSURLErrorCannotFindHost
        case -7, -118: mapped = NSURLErrorTimedOut
        case -100, -101, -102, -104, -109: mapped = NSURLErrorCannotConnectToHost
        case -299 ... -200: mapped = NSURLErrorServerCertificateUntrusted
        default: mapped = NSURLErrorUnknown
        }
        var info: [String: Any] = [NSURLErrorFailingURLErrorKey: url]
        if mapped == NSURLErrorUnknown {
            info[NSLocalizedDescriptionKey] = "The page couldn\u{2019}t load (\(name.replacingOccurrences(of: "net::", with: "")))."
        }
        loadError = PageLoadError(error: NSError(domain: NSURLErrorDomain, code: mapped, userInfo: info), attempted: url)
    }

    #if os(macOS)
    /// A Chromium page's alert, confirm or prompt, as WebKit's: Vega's sheet, offering from the second to stop them.
    /// `answer` gets whether it was accepted and, for a prompt, the text.
    public func chromiumDialog(_ kind: String, message: String, defaultText: String, host: String, over view: NSView,
                               answer: @escaping (Bool, String?) -> Void) {
        guard !jsDialogsSuppressed, !isAgentPage, let alerts = controller?.alerts else { return answer(false, nil) }
        let suppress = nextDialogSuppressor()
        switch kind {
        case "alert":
            alerts.presentAlert(message: message, host: host, over: view, onSuppress: suppress) { answer(true, nil) }
        case "confirm":
            alerts.presentConfirm(message: message, host: host, over: view, onSuppress: suppress) { answer($0, nil) }
        default:
            alerts.presentPrompt(prompt: message, defaultText: defaultText, host: host, over: view, onSuppress: suppress) {
                answer($0 != nil, $0)
            }
        }
    }
    #endif

    /// Whether this site's pop-ups without a click may open, by its Pop-ups setting, as in WebKit.
    public var chromiumAllowsPopups: Bool { !blocksPopups }

    /// A pop-up the page opened without a click, refused by the helper: reported as WebKit's are.
    public func chromiumPopupRefused(_ address: String) { noteBlockedPopup(address) }

    /// Where a pop-up Chromium opened from this page shows (it keeps its opener), as WebKit's do: a sign-in window in
    /// Peek over this page, anything else in a new tab. `make` gives the page Chromium already made, so nothing loads
    /// it again. False when it could not be shown. A `store` shows in WebKit, its window beside it (`storeWindow`).
    public func openChromiumPopup(url: URL, sized: Bool, store: Bool, foreground: Bool, make: (PageSession) -> ChromiumPage) -> Bool {
        guard let tabs = controller else { return false }
        if !store, !isAgentPage, isLikelyOAuthOrExternalWindow(url: url, sized: sized), let profile {
            let popup = PageSession(itemID: UUID(), url: url, title: url.host ?? url.absoluteString, isPrivate: isPrivate,
                                    controller: tabs)
            popup.detachedProfile = profile
            popup.detachedWindow = tabs.window(for: self)
            popup.popupOpenerID = itemID
            popup.chromium = make(popup)
            tabs.sessionDelegate?.presentPopupWindow(popup)
            return true
        }
        // As for WebKit: the preview follows its links in place, and a pinned page's link to another site opens over it.
        if !store, url.scheme == "http" || url.scheme == "https", isDetached && !isWebApp || shouldRedirectToPeek(url: url) {
            previewFromChromium(url)
            return false
        }
        guard let window = tabs.window(for: self),
              let id = tabs.open(url: url, in: window, placement: foreground ? .newTab : .background, from: itemID),
              let session = tabs.ensureSession(for: id) else { return false }
        if store { session.storeWindow = make(session); return true }
        session.chromium = make(session)
        tabs.refreshWindows(showing: id)
        return true
    }

    /// A link for the preview; one clicked in the preview loads there.
    public func previewFromChromium(_ url: URL) {
        if isDetached { load(url) } else if !isAgentPage { controller?.sessionDelegate?.presentPeek(url: url, from: self) }
    }

    /// The Chromium page closed itself (a sign-in pop-up that is done): its tab goes and the one that opened it shows.
    public func chromiumPageClosed() {
        chromium = nil
        storeWindow = nil
        if isDetached { onClose?(); return }
        guard let tabs = controller else { return }
        if let window = tabs.window(for: self), tabs.opener(of: itemID) != nil { tabs.returnToOpener(itemID, in: window) }
        else { tabs.close(itemID) }
    }

    /// Back to WebKit at the current address; the Chromium page closes.
    public func leaveChromium() {
        guard let page = chromium else { return }
        Task { @MainActor in
            await page.shareCookies()
            guard chromium === page else { return }
            chromium = nil
            page.close()
            for view in ownWebViews {
                view.setAllMediaPlaybackSuspended(false, completionHandler: nil)
                view.navigationDelegate = self
            }
            load(url)
            controller?.refreshWindows(showing: itemID)
        }
    }
}
