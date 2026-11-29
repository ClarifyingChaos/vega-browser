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
    }

    /// A form sent, or a click made inside the window, is you using it: the watch ends.
    func noteBlankPopupAction(_ action: WKNavigationAction, in webView: WKWebView) {
        guard blankPopupOpener != nil, action.targetFrame?.isMainFrame == true else { return }
        let ownClick = action.sourceFrame.webView === webView
            && [.linkActivated, .formSubmitted, .formResubmitted].contains(action.navigationType)
        if ownClick || action.request.httpMethod == "POST" { blankPopupOpener = nil }
    }

    /// False when this watched window may not show the response. It then closes, and its opener says a pop-up
    /// was blocked, with the address to open if it was wanted.
    func blankPopupMayShow(_ response: URLResponse) -> Bool {
        guard let openerID = blankPopupOpener, let url = response.url,
              let opener = controller?.session(for: openerID) else { return true }
        if BlankPopupRule.isTrustedFlow(url) { blankPopupOpener = nil }
        guard !BlankPopupRule.mayShow(url, mimeType: response.mimeType, openedBy: opener.url,
                                      sameSite: Self.isSameSite(url.host, opener.url.host)) else { return true }
        opener.noteBlockedPopup(url.absoluteString)
        // After WebKit's own callback returns.
        DispatchQueue.main.async { [weak self, weak opener] in
            guard let self, let controller = self.controller else { return }
            if self.isDetached { self.onClose?(); return }
            if let opener, let window = controller.window(for: opener) { controller.select(opener.itemID, in: window) }
            controller.close(self.itemID, archive: false)
        }
        return false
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
        if !blocksPopups { blockedPopup = nil }
        primaryWebView?.evaluateJavaScript("window.__vegaAllowPopups = \(!blocksPopups)", completionHandler: nil)
    }
}
