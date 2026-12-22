// Licensed under GPL-3.0. See LICENSE.
//
//  PiPManager.swift
//  Nook
//
//  Picture-in-Picture implementation using WebKit APIs.
//  Supports web video PiP via standard WebKit presentation mode APIs.
//

import Foundation
import AppKit
import WebKit
import NookWeb

@MainActor
final class PiPManager: NSObject {
    static let shared = PiPManager()

    /// Pages whose system picture-in-picture Nook started on a tab switch, so coming back to the
    /// tab can end it.
    private var automaticItems: Set<UUID> = []

    private override init() {
        super.init()
    }

    // MARK: - Web Video PiP

    /// Toggles picture-in-picture for the page's video, deciding from the video's own state.
    /// Only a displayed page has a view, so this never creates one.
    func requestPiP(for session: PageSession, webView: WKWebView? = nil) {
        automaticItems.remove(session.itemID)
        if session.chromium != nil { return setPiP(!session.hasPiPActive, for: session) }
        guard let webView = webView ?? session.assignedWebView else { return }
        run(Self.presentationScript(nil), for: session, in: webView)
    }

    /// `hasPiPActive` follows WebKit's own events (`pipStateChange`), not this request, since
    /// WebKit can decline it.
    func setPiP(_ on: Bool, for session: PageSession, webView: WKWebView? = nil) {
        if !on { automaticItems.remove(session.itemID) }
        if let page = session.chromium as? ChromiumTabPage { return page.setPiP(on) }
        guard let webView = webView ?? session.assignedWebView else { return }
        run(Self.presentationScript(on), for: session, in: webView)
    }

    /// Entered for the user, so `leaveAutomatic` can undo it when they come back. `screened`
    /// applies the rules that keep feed autoplay and reels out.
    func enterAutomatically(_ session: PageSession, webView: WKWebView, screened: Bool) {
        automaticItems.insert(session.itemID)
        run(Self.presentationScript(true, screened: screened), for: session, in: webView)
    }

    /// In the frame holding the video, where the page itself has none playing.
    private func run(_ script: String, for session: PageSession, in webView: WKWebView) {
        if !session.hasPlayingVideo, let frame = session.videoFrame?.info, let view = frame.webView {
            view.evaluateJavaScript(script, in: frame, in: .page, completionHandler: nil)
        } else {
            webView.evaluateJavaScript(script)
        }
    }

    func leaveAutomatic(_ session: PageSession) {
        guard automaticItems.contains(session.itemID) else { return }
        setPiP(false, for: session)
    }

    /// `on` nil toggles.
    static func presentationScript(_ on: Bool?, screened: Bool = false) -> String {
        let mode = on.map { $0 ? "'picture-in-picture'" : "'inline'" }
            ?? "(v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture')"
        return """
        (function() {
            \(SidebarPiPController.pickerScript)
            const v = nookPickVideo();
            if (!v || v.disablePictureInPicture || typeof v.webkitSetPresentationMode !== 'function'
                || !v.webkitSupportsPresentationMode('picture-in-picture')) return false;
            \(screened ? "if (nookRefusesAutomatic(v)) return false;" : "")
            v.webkitSetPresentationMode(\(mode));
            return true;
        })();
        """
    }
}
