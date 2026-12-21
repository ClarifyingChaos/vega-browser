// Licensed under GPL-3.0. See LICENSE.

import Foundation
import NookSettings
#if os(macOS)
import AppKit
#endif

/// A page Vega's Chromium engine shows instead of WebKit (docs/CHROMIUM-PLAN.md). The app provides it.
@MainActor
public protocol ChromiumPage: AnyObject {
    func load(_ url: URL)
    func goBack()
    func goForward()
    func reload()
    func stop()
    func close()
    func hardReload()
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
}

extension PageSession {
    /// Set by the app: the Chromium page that takes a main-frame load of this address, or nil to keep it in WebKit.
    @MainActor public static var chromiumRoute: ((PageSession, URL) -> ChromiumPage?)?

    /// True when the load went to Chromium. WebKit's page stays as it was (loading another would overwrite the
    /// tab's address) but stops and stays silent.
    func routeToChromium(_ url: URL) -> Bool {
        guard chromium == nil, !isAgentPage, !isQuiet, let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let page = Self.chromiumRoute?(self, url) else { return false }
        chromium = page
        load(url)
        controller?.refreshWindows(showing: itemID)  // The window swaps WebKit's view for Chromium's.
        if let view = primaryWebView {
            view.stopLoading()
            view.pauseAllMediaPlayback(completionHandler: nil)
            view.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        }
        return true
    }

    /// A main frame began loading: an error page Nook put up goes, and dialogs count afresh.
    public func chromiumLoadStarted() {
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
    public func chromiumLoadFinished() { offerTranslationIfNeeded() }

    /// A main-frame load failed: Vega's error page, as for WebKit. `code` and `name` are Chromium's net error.
    public func chromiumLoadFailed(code: Int, name: String, url: URL) {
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
    /// it again. False when it could not be shown.
    public func openChromiumPopup(url: URL, sized: Bool, foreground: Bool, make: (PageSession) -> ChromiumPage) -> Bool {
        guard let tabs = controller else { return false }
        if !isAgentPage, isLikelyOAuthOrExternalWindow(url: url, sized: sized), let profile {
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
        if url.scheme == "http" || url.scheme == "https", isDetached || shouldRedirectToPeek(url: url) {
            previewFromChromium(url)
            return false
        }
        guard let window = tabs.window(for: self),
              let id = tabs.open(url: url, in: window, placement: foreground ? .newTab : .background, from: itemID),
              let session = tabs.ensureSession(for: id) else { return false }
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
        if isDetached { onClose?(); return }
        guard let tabs = controller else { return }
        if let window = tabs.window(for: self), tabs.opener(of: itemID) != nil { tabs.returnToOpener(itemID, in: window) }
        else { tabs.close(itemID) }
    }

    /// Back to WebKit at the current address; the Chromium page closes.
    public func leaveChromium() {
        guard let page = chromium else { return }
        chromium = nil
        page.close()
        primaryWebView?.setAllMediaPlaybackSuspended(false, completionHandler: nil)
        load(url)
        controller?.refreshWindows(showing: itemID)
    }
}
