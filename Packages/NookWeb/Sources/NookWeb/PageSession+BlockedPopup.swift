// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+BlockedPopup.swift
//  NookWeb
//
//  The window the pop-up guard last refused on this page, and what can be done with it.
//

import Foundation
import NookBlocker
import NookSettings
import WebKit

extension PageSession {
    /// Web addresses only, and only while this site's pop-ups are blocked.
    func noteBlockedPopup(_ address: String) {
        guard blocksPopups, address.count < 8_000, let url = URL(string: address),
              ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil else { return }
        blockedPopup = url
        // Reported only just after a click, so the person is told then and there.
        if popupNotices < 3 { popupNotices += 1; showsPopupNotice = true }
    }

    /// A form sent, or a click made inside the window, is you using it: the watch ends.
    func noteBlankPopupAction(_ action: WKNavigationAction, in webView: WKWebView) {
        guard blankPopupOpener != nil, action.targetFrame?.isMainFrame == true else { return }
        // Where the window was first sent, before any redirect.
        if blankPopupRequested == nil, let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased()) {
            blankPopupRequested = url
        }
        let ownClick = action.sourceFrame.webView === webView
            && [.linkActivated, .formSubmitted, .formResubmitted].contains(action.navigationType)
        if ownClick || action.request.httpMethod == "POST" { blankPopupOpener = nil }
    }

    /// Answers false when this watched window may not show the response. It then closes, and its opener says a
    /// pop-up was blocked, with the address to open if it was wanted. A window that went to the link you clicked
    /// on the opener may show it.
    func blankPopupMayShow(_ response: URLResponse, decide: @escaping @MainActor (Bool) -> Void) {
        guard let openerID = blankPopupOpener, let url = response.url,
              let opener = controller?.session(for: openerID) else { return decide(true) }
        if BlankPopupRule.isTrustedFlow(url) { blankPopupOpener = nil }
        guard !BlankPopupRule.mayShow(url, mimeType: response.mimeType, openedBy: opener.url,
                                      sameSite: Self.isSameSite(url.host, opener.url.host)) else { return decide(true) }
        let visited = [blankPopupRequested, url].compactMap { $0 }
        guard let view = opener.primaryWebView else { return refuseBlankPopup(url, from: opener, decide: decide) }
        // Asked of the guard script, which records real clicks only and which a page cannot replace.
        view.evaluateJavaScript("window.__vegaClickedLink ? window.__vegaClickedLink() : ''") { [weak self] result, _ in
            guard let self else { return decide(false) }
            if let link = (result as? String).flatMap(URL.init(string:)), BlankPopupRule.isClickedLink(link, visited) {
                self.blankPopupOpener = nil
                return decide(true)
            }
            self.refuseBlankPopup(url, from: opener, decide: decide)
        }
    }

    private func refuseBlankPopup(_ url: URL, from opener: PageSession, decide: @MainActor (Bool) -> Void) {
        opener.noteBlockedPopup(url.absoluteString)
        // After WebKit's own callback returns.
        DispatchQueue.main.async { [weak self, weak opener] in
            guard let self, let controller = self.controller else { return }
            if self.isDetached { self.onClose?(); return }
            if let opener, let window = controller.window(for: opener) { controller.select(opener.itemID, in: window) }
            controller.close(self.itemID, archive: false)
        }
        decide(false)
    }

    /// Opens the refused address once, in a new tab. The site stays blocked.
    public func openBlockedPopup() {
        guard let url = blockedPopup, let controller, let window = controller.window(for: self),
              let id = controller.open(url: url, in: window, placement: .newTab, from: itemID) else { return }
        // A tab that only receives a download closes itself, as a tab the page opened would.
        controller.session(for: id)?.openedByPage = true
        blockedPopup = nil
    }

    /// The page showing learns the new choice at once; later pages are told as they load.
    public func popupChoiceChanged() {
        if !blocksPopups { blockedPopup = nil; showsPopupNotice = false }
        primaryWebView?.evaluateJavaScript("window.__vegaAllowPopups = \(!blocksPopups)", completionHandler: nil)
    }
}
