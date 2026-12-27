// Licensed under GPL-3.0. See LICENSE.
#if os(macOS)
import Foundation
import NookBlocker
import NookSettings
import NookTweaks

/// Vega's rules for a page about to load. WebKit asks for them step by step (decidePolicyFor); Chromium's helper holds each
/// page's request until `chromiumLoad` answers.
extension PageSession {
    /// Air Traffic Control: a page of another site that has a space of its own opens there instead.
    func goesToItsSpace(_ url: URL) -> Bool {
        guard let here = SitePreferences.key(for: self.url.host), let there = SitePreferences.key(for: url.host), here != there else { return false }
        return controller?.siteRouting.applyRoute(url: url, from: self) == true
    }

    /// What the helper does with a page: `stop`, another `address`, or the page with these settings and scripts.
    /// `clicked`: the person followed a link to it.
    public func chromiumLoad(of url: URL, method: String, clicked: Bool) -> [String: Any] {
        guard let controller else { return [:] }
        let settings = controller.settings
        // A form's page is never sent elsewhere: what it carries would be lost.
        if method == "GET" {
            // Past three the server is sending it back each time, as in WebKit.
            if navigationRewrites < 3,
               let better = controller.blocker.urlSkipTarget(for: url, from: self.url, tab: self)
                   ?? (removesTrackingFromLinks ? controller.blocker.strippedTrackingParams(for: url, tab: self) : nil)
                   ?? RedditTweaks.hotURL(for: url, settings: settings)
                   ?? (settings.youTubeHideShorts ? youTubeShortsWatchURL(url) : nil) {
                navigationRewrites += 1
                return ["address": better.absoluteString]
            }
            if goesToItsSpace(url) { return ["stop": true] }
            if clicked, !isDetached, !OAuthDetector.isLikelyOAuthURL(url), shouldRedirectToPeek(url: url) {
                previewFromChromium(url)
                return ["stop": true]
            }
        }
        return chromiumRules(for: url)
    }

    /// The settings and scripts alone. A new tab brings them along: a page that a service worker answers may beat the question.
    public func chromiumRules(for url: URL) -> [String: Any] {
        guard let controller else { return [:] }
        let settings = controller.settings, site = SitePreferences.shared.prefs(for: url.host)
        var own = [YouTubeTweaks.source(for: url, settings: settings), controller.sponsorBlock.source(for: url)]
        var page = [FacebookTweaks.source(for: url, settings: settings), RedditTweaks.source(for: url, settings: settings)]
        if let social = SocialImageTweaks.sources(for: url, settings: settings) { own.append(social.own); page.append(social.page) }
        if isWebApp { page.append(WebApp.displayMode) }
        if showsLinkPreviews { own.append(WebContextMenuBridge.previewSource) }
        // Chromium runs them before the page has its root element; WebKit's document start is after it.
        let mainOnly = { (source: String) in """
            if (window.top === window) (run => {
                if (document.documentElement) return run();
                new MutationObserver((_, seen) => { if (document.documentElement) { seen.disconnect(); run(); } }).observe(document, { childList: true });
            })(() => {
            \(source)
            });
            """ }
        return ["own": [Self.linkHints].compactMap(\.self) + own.compactMap(\.self).map(mainOnly), "page": page.compactMap(\.self).map(mainOnly),
                "everyFrame": site.autoplay.flatMap(Self.autoplayScript) ?? "",
                "javaScript": site.javaScript != false, "mobile": site.mobileSite == true,
                "warnBeforeHTTP": settings.warnBeforeHTTP]
    }

    static let linkHints = Bundle.module.url(forResource: "link-hints", withExtension: "js", subdirectory: "Resources")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// A site's Auto-Play choice, which Chromium has no setting for: what starts before the person touched the page stops.
    static func autoplayScript(_ choice: SiteAutoplay) -> String? {
        guard choice != .allowAll else { return nil }
        return """
        (() => {
            if (typeof HTMLMediaElement === 'undefined') return;
            const refused = m => !navigator.userActivation.hasBeenActive && (\(choice == .never) || (!m.muted && m.volume > 0));
            const play = HTMLMediaElement.prototype.play;
            HTMLMediaElement.prototype.play = function () {
                return refused(this) ? Promise.reject(new DOMException('The page may not start this by itself.', 'NotAllowedError')) : play.apply(this, arguments);
            };
            for (const type of ['play', 'volumechange']) document.addEventListener(type, e => {
                if (e.target instanceof HTMLMediaElement && !e.target.paused && refused(e.target)) e.target.pause();
            }, true);
        })();
        """
    }

    // MARK: What the scripts say

    var showsLinkPreviews: Bool { controller?.settings.linkPreviews == true && !isPrivate && !isAgentPage }

    func linkPreviewAsked(_ body: [String: Any]) {
        guard showsLinkPreviews || body["linkPreview"] is NSNull else { return }
        linkPreview = (body["linkPreview"] as? String).flatMap(URL.init(string:)).map { url in
            let number = { (key: String) in (body[key] as? NSNumber)?.doubleValue ?? 0 }
            return LinkPreviewTarget(url: url, rect: CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height")))
        }
    }

    /// Only a YouTube page has a reason to ask for segments or report a skip.
    func sponsorBlockAsked(_ body: Any, host: String, deliver: @escaping @MainActor ([SponsorBlockSegment]) -> Void) {
        guard let sponsorBlock = controller?.sponsorBlock, sponsorBlock.isYouTubeDomain(host), let body = body as? [String: Any] else { return }
        switch body["type"] as? String {
        case "video-changed":
            guard let video = body["videoID"] as? String, video.range(of: "^[A-Za-z0-9_-]{11}\\z", options: .regularExpression) != nil else { return }
            Task { deliver(await sponsorBlock.fetchSegments(for: video)) }
        case "segment-skipped":
            guard let uuid = body["uuid"] as? String, uuid.range(of: "^[0-9a-f]{64,}\\z", options: .regularExpression) != nil else { return }
            sponsorBlock.reportViewedSegment(uuid: uuid, isPrivate: isPrivate)
        default: break
        }
    }

    /// A message from one of Vega's own scripts in a Chromium page, by the handler it is for in WebKit.
    public func chromiumScriptMessage(to handler: String, _ body: Any, host: String) -> Any? {
        switch handler {
        case "nookLinkPreviewGate": return showsLinkPreviews
        case "contextMenuPayload": if let body = body as? [String: Any] { linkPreviewAsked(body) }
        case "nookSocialImageDownload": SocialImageTweaks.downloadAsked(body) { chromium?.download($0) }
        case "nookSponsorBlock":
            sponsorBlockAsked(body, host: host) { [weak self] segments in
                guard let chromium = self?.chromium, let script = self?.controller?.sponsorBlock.delivery(of: segments) else { return }
                Task { _ = await chromium.evaluate(script, world: Self.chromiumWorld) }
            }
        default: break
        }
        return nil
    }

    /// The world Vega's own scripts run in on a Chromium page, the helper's PasswordWorld.
    static let chromiumWorld = "VegaPasswords"
}
#endif
