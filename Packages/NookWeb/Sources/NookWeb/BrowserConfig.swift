// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserConfig.swift
//  Nook
//
//  Created by Maciek Bagiński on 31/07/2025.
//

import SwiftUI
import WebKit
import NookBlocker

public class BrowserConfiguration {
    public static let shared = BrowserConfiguration()
    
    private init() {}
    
    public lazy var webViewConfiguration: WKWebViewConfiguration = {
        let config = WKWebViewConfiguration()
        #if os(macOS)
        BrowserConfiguration.applyProcessPool(to: config)
        #endif

        // Use default website data store for normal browsing
        // Extensions use their own separate persistent storage managed by Apple
        config.websiteDataStore = WKWebsiteDataStore.default()

        // Configure JavaScript preferences for extension support
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        config.defaultWebpagePreferences = preferences

        // Core WebKit preferences for extensions
        config.preferences.javaScriptCanOpenWindowsAutomatically = false

        // FORK: Global Privacy Control, the signal that this person does not want their data sold or shared. Sites
        // read it here; `PageSession.loadPage` also sends the header with the loads Vega starts itself. And no
        // `<a ping>` click reports: WebKit has no setting for them, so the attribute goes before the click acts on it.
        config.userContentController.addUserScript(WKUserScript(
            source: """
            // Nook privacy signals
            if (!('globalPrivacyControl' in Navigator.prototype)) {
                Object.defineProperty(Navigator.prototype, 'globalPrivacyControl', { get: () => true, enumerable: true, configurable: true });
            }
            for (const type of ['click', 'auxclick']) {
                window.addEventListener(type, event => {
                    for (const node of event.composedPath()) if (node.hasAttribute?.('ping')) node.removeAttribute('ping');
                }, true);
            }
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))

        // Media settings — use macOS default (no restrictions, matching Safari behavior).
        // [.audio] blocks programmatic play() for media with audio tracks, which breaks
        // YouTube autoplay since SPA navigations call play() outside user-gesture context.
        config.mediaTypesRequiringUserActionForPlayback = []
        
        // "mediaDevicesEnabled" stays unset: it crashes WebContent (sandbox-denied AudioComponentRegistrar).
        // Pages still get mic and camera from the Info.plist usage strings and device entitlements.

        // CRITICAL: Enable HTML5 Fullscreen API
        config.preferences.isElementFullscreenEnabled = true

        // Enable background media playback
        config.allowsAirPlayForMediaPlayback = true
        
        // User agent for better compatibility with Client Hints support
        config.applicationNameForUserAgent = "Version/\(PlatformUserAgent.safariVersion) Safari/605.1.15"

        // Clipboard, picture-in-picture, inline playback and the inspector are spelled differently
        // per platform; see BrowserConfig+macOS.swift and BrowserConfig+iOS.swift.
        BrowserConfiguration.applyPlatformPreferences(to: config)

        // Note: webExtensionController will be set by ExtensionManager during initialization

        // MARK: Passkey suppression
        // Pending Apple approval of com.apple.developer.web-browser.public-key-credential,
        // tell websites we don't support platform authenticators so they won't prompt for passkeys.
        // TODO: Remove this once the entitlement is granted.
        let passkeySuppress = WKUserScript(
            source: """
            // Nook Passkey Suppression
            (function() {
                if (window.PublicKeyCredential) {
                    PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable = function() {
                        return Promise.resolve(false);
                    };
                    if (PublicKeyCredential.isConditionalMediationAvailable) {
                        PublicKeyCredential.isConditionalMediationAvailable = function() {
                            return Promise.resolve(false);
                        };
                    }
                }
            })();
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(passkeySuppress)

        // Keyboard clicking (from satyasaibhushan/Nook): Option-F labels what is clickable in view. See Resources/link-hints.js.
        // Its own world, so a page cannot see or fake the labels.
        if let url = Bundle.module.url(forResource: "link-hints", withExtension: "js", subdirectory: "Resources"),
           let source = try? String(contentsOf: url, encoding: .utf8) {
            config.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .world(name: "VegaLinkHints"))
            )
        }

        // FORK: whether a page holds unsent writing (Resources/unsent-text.js), so it is not unloaded, and whether a
        // video plays in a frame (Resources/frame-video.js), for picture-in-picture. Their own worlds, so a page
        // cannot claim either.
        for (name, world) in [("unsent-text", PageSession.unsentTextWorld), ("frame-video", PageSession.frameVideoWorld)] {
            guard let url = Bundle.module.url(forResource: name, withExtension: "js", subdirectory: "Resources"),
                  let source = try? String(contentsOf: url, encoding: .utf8) else { continue }
            config.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        }

        // FORK: slim page scrollbars, the same thickness as the sidebar's: a 6 pt pill with 3 pt of space around it, on a clear track (the space is a transparent border, so the pill stays round),
        // instead of the system's wide bar. Added at the end of the document's head so the page's own sheets come first.
        config.userContentController.addUserScript(WKUserScript(
            source: """
            // Nook slim scrollbars
            (function() {
                // !important, and an adopted sheet (which sorts after the page's own), so a site that styles its scrollbars
                // itself (Pinterest does) still gets the slim one.
                // WebKit paints a transparent corner opaque white, and the rounded window clips that square into a white
                // wedge at the bottom-right. So the corner takes the page's own colour, resampled as the page settles.
                const bg = () => {
                    for (const el of [document.body, document.documentElement]) {
                        if (!el) continue;
                        const c = getComputedStyle(el).backgroundColor;
                        if (c && c !== 'rgba(0, 0, 0, 0)' && c !== 'transparent') return c;
                    }
                    // The page's own canvas: dark for a page that sets color-scheme dark, whatever the Mac is in.
                    return 'Canvas';
                };
                // The track is painted white the same way when the Mac shows scroll bars all the time, so it gets the colour too.
                // The page session samples what the page really paints and sets --vega-gutter; bg() is the guess until then.
                const col = () => 'var(--vega-gutter,' + bg() + ')';
                const css = () => '::-webkit-scrollbar{width:12px !important;height:12px !important;background:' + col() + ' !important}' +
                            '::-webkit-scrollbar-track,::-webkit-scrollbar-track-piece{background:' + col() + ' !important}' +
                            '::-webkit-scrollbar-button{display:none !important;width:0 !important;height:0 !important}' +
                            '::-webkit-scrollbar-corner{background:' + col() + ' !important}' +
                            '::-webkit-scrollbar-thumb{background:rgba(128,128,128,.55) !important;border-radius:6px !important;border:3px solid transparent !important;background-clip:padding-box !important;min-height:34px}' +
                            '::-webkit-scrollbar-thumb:hover{background:rgba(128,128,128,.8) !important}';
                let sheet = null, style = null;
                const apply = () => {
                    if (sheet) { sheet.replaceSync(css()); return; }
                    if (style) { style.textContent = css(); return; }
                    try { sheet = new CSSStyleSheet(); sheet.replaceSync(css()); document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet]; }
                    catch (e) { sheet = null; style = document.createElement('style'); style.textContent = css(); (document.head || document.documentElement).appendChild(style); }
                };
                apply();
                document.addEventListener('DOMContentLoaded', apply);
                window.addEventListener('load', () => { apply(); setTimeout(apply, 1000); });
                window.addEventListener('resize', apply);
            })();
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))

        // Web notifications, through the tab (WebNotifications.swift): top frames only, where a site asks.
        config.userContentController.addUserScript(WKUserScript(
            source: WebNotificationScript.source, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        // FORK: pop-up ads. Ad scripts open their window on any click by making a link and clicking it from script,
        // or by calling window.open. Neither is a link you clicked: a window to another site opens only when the click
        // you made landed on a link or a button. Runs in every frame and always; on a site the person allowed (or with blocking
        // off) it steps aside: every frame asks the tab through `vegaPopupPolicy` (PopupPolicyReply).
        do {
            config.userContentController.addUserScript(WKUserScript(
                source: """
                // Nook popup guard
                (function() {
                    if (window.__vegaPopupGuard) return;
                    Object.defineProperty(window, '__vegaPopupGuard', { value: true });
                    // The tab's own choice for its site. A frame inside the page cannot see the main frame's flag, so each frame
                    // asks the tab once as it starts; the answer is about the page the tab shows, not the frame's own site.
                    let siteAllows = false;
                    // Kept from the start, before the page can put its own in its place.
                    let ask = null;
                    try { ask = (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.vegaPopupPolicy) || null; } catch (e) {}
                    // Only ever the app's answer: nothing the page can write allows its own windows. The app calls this
                    // again when your choice for the site changes.
                    const refresh = () => { try { if (ask) ask.postMessage(null).then(v => { siteAllows = v === true; }, () => {}); } catch (e) {} };
                    Object.defineProperty(window, '__vegaRefreshPopups', { value: refresh });
                    refresh();
                    const bare = h => h.replace(/^www\\./, '');
                    const sameSite = url => {
                        // A blob address has no host of its own: it belongs to the page whose origin it carries, and only
                        // that page can make one. Invoices and previews open this way.
                        try { const t = new URL(url, location.href);
                              if (t.protocol === 'blob:') return t.origin === location.origin;
                              const a = bare(t.hostname), b = bare(location.hostname);
                              return a === b || a.endsWith('.' + b) || b.endsWith('.' + a); } catch (e) { return true; }
                    };
                    // The last click you made, and the link it landed on, if any. A player's play button is a control too,
                    // and ad scripts ride on exactly that click, so only the link you really clicked may open elsewhere.
                    let trusted = { at: 0, href: '' };
                    Object.defineProperty(window, '__vegaClick', { value: () => ({ at: trusted.at, href: trusted.href }) });
                    // A mail app opens the link you clicked inside its message frame, so the latest click in any frame of this
                    // site counts. Another site's frame cannot be read, so an ad's frame neither lends nor borrows a click.
                    const lastClick = () => { let best = trusted;
                        const read = w => { try { const c = w.__vegaClick(); if (c.at > best.at) best = c; } catch (e) {}
                            try { for (let i = 0; i < w.length; i++) read(w[i]); } catch (e) {} };
                        read(window.top); return best; };
                    // For the app, when a blank window goes to another site: was that the link just clicked?
                    Object.defineProperty(window, '__vegaClickedLink', { value: () => { const c = lastClick();
                        return Date.now() - c.at < 15000 ? c.href : ''; } });
                    // A link to another site that covers the page and shows nothing is an ad laid over the video: your click
                    // is not given to it, and it is removed so the next click reaches the page.
                    const coversPage = a => {
                        const r = a.getBoundingClientRect();
                        if (r.width * r.height < 0.3 * innerWidth * innerHeight) return false;
                        const empty = !a.textContent.trim() && !a.querySelector('img, svg, video, canvas, picture, iframe, input, button');
                        return empty || parseFloat(getComputedStyle(a).opacity) < 0.1;
                    };
                    addEventListener('click', e => {
                        if (!e.isTrusted) return;
                        const a = e.target && e.target.closest && e.target.closest('a[href]');
                        if (a && !sameSite(a.href) && coversPage(a)) { e.preventDefault(); e.stopImmediatePropagation(); a.remove(); return; }
                        trusted.at = Date.now(); trusted.href = a ? a.href : '';
                    }, true);
                    const sameHost = (x, y) => { try { return new URL(x, location.href).hostname === new URL(y, location.href).hostname; } catch (e) { return false; } };
                    // Sign-in and payment windows are opened by a button on purpose.
                    const signIn = u => { try { const t = new URL(u, location.href);
                        return /(^|\\.)(accounts\\.google|appleid\\.apple|login\\.microsoftonline|login\\.live|github|facebook|discord|auth0|okta|paypal|stripe|twitter|x|linkedin|amazon|slack|zoom)\\.(com|us)$/i.test(t.hostname)
                            || /\\/(oauth|oauth2|authorize|login|signin|sso|saml|auth|checkout|pay)(\\/|$|\\?)/i.test(t.pathname); } catch (e) { return false; } };
                    // Share buttons open the network's own share address (a tweet, a post, a pin), never an ad domain.
                    const share = u => { try { const t = new URL(u, location.href); const h = t.hostname.replace(/^www\\./, '');
                        const net = /(^|\\.)(twitter\\.com|x\\.com|facebook\\.com|linkedin\\.com|pinterest\\.[a-z.]+|reddit\\.com|tumblr\\.com|vk\\.com|t\\.me|telegram\\.me|wa\\.me|whatsapp\\.com|api\\.whatsapp\\.com|line\\.me|weibo\\.com|ok\\.ru|bsky\\.app|threads\\.net|mastodon\\.social|getpocket\\.com|flipboard\\.com|buffer\\.com|mail\\.google\\.com|outlook\\.live\\.com)$/i.test(h);
                        return net && /(share|sharer|intent|submit|post|compose|dialog|send|pin\\/create|add)/i.test(t.pathname + t.search); } catch (e) { return false; } };
                    // A site's own link-out page (behance.net/…?url=https://their.site) carries the real address in its query.
                    const carriedBy = (href, url) => { try { const h = new URL(url, location.href).hostname;
                        return [...new URL(href, location.href).searchParams.values()].some(v => { try { return new URL(v).hostname === h; } catch (e) { return false; } }); } catch (e) { return false; } };
                    // Drive and Docs hand a file over in a window on another Google host, from a menu rather than a link.
                    // Without this the window was silently refused, and no download or Save dialog ever came.
                    const googleFile = url => { try { const t = new URL(url, location.href);
                        return t.protocol === 'https:' && /^(drive|docs)\\.google\\.com$/.test(location.hostname)
                            && /^((drive|docs|drive\\.usercontent)\\.google\\.com|([a-z0-9-]+\\.)+googleusercontent\\.com)$/.test(t.hostname); } catch (e) { return false; } };
                    // The names TrustedSites.swift holds. Mail and work apps: what you click there opens. Their buttons and
                    // calendar cards are not links, and some sit in another origin's frame, so a live user activation counts.
                    const workSites = /^(mail\\.google\\.com|calendar\\.google\\.com|docs\\.google\\.com|drive\\.google\\.com|chat\\.google\\.com|meet\\.google\\.com|outlook\\.live\\.com|outlook\\.office\\.com|outlook\\.office365\\.com|teams\\.microsoft\\.com|teams\\.live\\.com|app\\.slack\\.com|mail\\.zoho\\.com|mail\\.zoho\\.in|mail\\.proton\\.me|mail\\.yahoo\\.com|www\\.icloud\\.com)$/;
                    const meetings = /^(meet\\.google\\.com|([a-z0-9-]+\\.)*zoom\\.us|([a-z0-9-]+\\.)*zoom\\.com|teams\\.microsoft\\.com|teams\\.live\\.com|([a-z0-9-]+\\.)*webex\\.com)$/;
                    // Kept from the start, before the page can put its own in its place.
                    const activation = typeof navigator === 'object' ? navigator.userActivation : null;
                    const justClicked = () => Date.now() - lastClick().at < 1500 || !!(activation && activation.isActive);
                    // The tab's own site, not a frame's, where it can be read.
                    const atWork = () => { let l = location; try { l = window.top.location; l.hostname.length; } catch (e) { l = location; }
                        return l.protocol === 'https:' && workSites.test(l.hostname); };
                    const meeting = url => { try { const t = new URL(url, location.href);
                        return t.protocol === 'https:' && meetings.test(t.hostname); } catch (e) { return false; } };
                    const known = url => (atWork() || meeting(url)) && justClicked();
                    const mayOpen = url => known(url) || siteAllows || sameSite(url) || signIn(url) || share(url) || googleFile(url) || clickedFor(url);
                    const clickedFor = url => { const c = lastClick();
                        return Date.now() - c.at < 1500 && !!c.href && (sameHost(url, c.href) || carriedBy(c.href, url)); };
                    // A window refused just after your own click is one you may have wanted, so the tab is told and shows
                    // it in the address field. One nobody clicked for says nothing.
                    const refused = url => { try { if (ask && Date.now() - lastClick().at < 1500)
                        ask.postMessage({ blocked: new URL(String(url), location.href).href }).catch(() => {}); } catch (e) {} };
                    const opensNewWindow = a => { const t = (a.target || '').toLowerCase(); return t && t !== '_self' && t !== '_top' && t !== '_parent'; };

                    // A link clicked or "dispatched" by script, to another site, in a new window.
                    const click = HTMLAnchorElement.prototype.click;
                    HTMLAnchorElement.prototype.click = function() {
                        if (opensNewWindow(this) && !mayOpen(this.href)) { refused(this.href); return; }
                        return click.apply(this, arguments);
                    };
                    const dispatch = HTMLAnchorElement.prototype.dispatchEvent;
                    HTMLAnchorElement.prototype.dispatchEvent = function(e) {
                        if (e && e.type === 'click' && !e.isTrusted && opensNewWindow(this) && !mayOpen(this.href)) { refused(this.href); return false; }
                        return dispatch.apply(this, arguments);
                    };
                    document.addEventListener('click', e => {
                        if (e.isTrusted) return;
                        const a = e.target && e.target.closest && e.target.closest('a[href]');
                        if (a && opensNewWindow(a) && !mayOpen(a.href)) { e.preventDefault(); e.stopImmediatePropagation(); refused(a.href); }
                    }, true);

                    // window.open to another site, unless it is the link you clicked or a sign-in or payment window.
                    const open = window.open;
                    window.open = function(url) {
                        // A blank window opens, as `window.open()` does; where it goes is judged natively (BlankPopupRule).
                        if (url && !/^about:blank([?#]|$)/i.test(String(url)) && !mayOpen(String(url))) { refused(url); return null; }
                        return open.apply(this, arguments);
                    };
                })();
                """,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            ))
        }

        // FORK: relay-only WebRTC when the person turned it on (read once, at start-up).
        if UserDefaults.standard.bool(forKey: "settings.webRTCRelayOnly") {
            config.userContentController.addUserScript(WKUserScript(
                source: """
                // Nook WebRTC relay
                (function() {
                    const Native = window.RTCPeerConnection || window.webkitRTCPeerConnection;
                    if (!Native) return;
                    function Relay(configuration, constraints) {
                        const c = Object.assign({}, configuration || {});
                        c.iceTransportPolicy = 'relay';
                        return new Native(c, constraints);
                    }
                    Relay.prototype = Native.prototype;
                    Object.setPrototypeOf(Relay, Native);
                    window.RTCPeerConnection = Relay;
                    if (window.webkitRTCPeerConnection) window.webkitRTCPeerConnection = Relay;
                })();
                """,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            ))
        }

        return config
    }()

    /// Optional hook for ContentBlockerManager to apply rule lists to new controllers.
    public var contentRuleListApplicator: ((WKUserContentController) -> Void)?

    // MARK: - Fresh User Content Controller
    // Creates a fresh WKUserContentController but preserves Nook's own shared
    // user scripts. This avoids cross-tab handler conflicts while keeping
    // scripts that must be present on every tab.
    //
    // Only Nook-owned scripts are copied. WKWebExtensionController injects its
    // content scripts into every new controller itself, so copying them here as
    // well would hand each new tab two of each. See WKUserScript+NookOwned.
    public func freshUserContentController() -> WKUserContentController {
        let controller = WKUserContentController()
        for script in webViewConfiguration.userContentController.userScripts.nookOwned {
            controller.addUserScript(script)
        }
        // The page's top strip drags the window only over empty space, not over text.
        MainActor.assumeIsolated { TitleBandProbe.install(in: controller) }
        // Apply content blocker rule lists if available
        contentRuleListApplicator?(controller)
        return controller
    }

    // MARK: - Cache-Optimized Configuration
    // Derives from shared config to preserve process pool + extension controller
    public func cacheOptimizedWebViewConfiguration() -> WKWebViewConfiguration {
        let config = webViewConfiguration.copy() as! WKWebViewConfiguration
        config.userContentController = freshUserContentController()
        return config
    }

    // MARK: - Profile-Aware Configurations
    // Derive from the shared config so extension controller + process pool are inherited
    @MainActor
    /// `base` is the configuration of the page's extension set; nil is the shared one.
    public func webViewConfiguration(for profile: Profile, base: WKWebViewConfiguration? = nil) -> WKWebViewConfiguration {
        let config = (base ?? webViewConfiguration).copy() as! WKWebViewConfiguration

        // Fresh UCC per tab to avoid cross-tab handler conflicts (preserves shared scripts)
        config.userContentController = freshUserContentController()

        // Use the profile's website data store for isolation
        // Private pages keep the controller; WebKit runs only extensions with
        // `hasAccessToPrivateData` in a non-persistent store's pages.
        config.websiteDataStore = profile.dataStore
        // A tab waking from sleep gets back any sign-in cookie the store lost while nothing was using it.
        profile.reapplyMissingSessionCookies()

        return config
    }

    // MARK: - Chrome Web Store Integration
    
    /// Get the Web Store injector script
    public static func webStoreInjectorScript() -> WKUserScript? {
        guard let scriptPath = Bundle.main.path(forResource: "WebStoreInjector", ofType: "js"),
              let scriptSource = try? String(contentsOfFile: scriptPath, encoding: .utf8) else {
            return nil
        }
        
        return WKUserScript(
            source: scriptSource,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
    }
}
