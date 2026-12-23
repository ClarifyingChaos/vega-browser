// Licensed under GPL-3.0. See LICENSE.
//
//  WebNotifications.swift
//  NookWeb
//
//  Web notifications. WebKit on the Mac has no delegate for them, so the page's `Notification` is Vega's own:
//  it asks the tab, the tab asks the person once per site, and an allowed site's notification goes to macOS.
//

#if canImport(AppKit)
import AppKit
#endif
import NookSettings
import UserNotifications
import WebKit

/// The page's side, in every top frame at document start. Kept from the start, before the page can replace it.
public enum WebNotificationScript {
    static let source = """
    // Nook notifications (the prefix marks it as Vega's own, so every tab gets it)
    (function() {
        if (window.__vegaNotify) return;
        Object.defineProperty(window, '__vegaNotify', { value: true });
        let port = null;
        try { port = window.webkit.messageHandlers.vegaNotify || null; } catch (e) {}
        if (!port || !window.isSecureContext) return;
        const send = m => { try { return port.postMessage(m); } catch (e) { return Promise.reject(e); } };
        let state = 'default';
        send({ op: 'state' }).then(v => { state = v; }, () => {});
        const live = new Map();
        let next = 1;
        const text = (v, n) => String(v == null ? '' : v).slice(0, n);
        const fire = (n, type) => { const e = new Event(type); const h = n['on' + type];
            if (typeof h === 'function') { try { h.call(n, e); } catch (x) {} } n.dispatchEvent(e); };
        class Notification extends EventTarget {
            constructor(title, options) {
                super();
                if (!arguments.length) throw new TypeError("Failed to construct 'Notification': 1 argument required.");
                const o = options || {};
                this.title = text(title, 256); this.body = text(o.body, 1024); this.tag = text(o.tag, 128);
                this.icon = text(o.icon, 2048); this.data = o.data === undefined ? null : o.data;
                this.silent = !!o.silent; this.requireInteraction = !!o.requireInteraction;
                this.onclick = this.onshow = this.onclose = this.onerror = null;
                const id = next++;
                Object.defineProperty(this, '__id', { value: id });
                live.set(id, this);
                send({ op: 'show', id, title: this.title, body: this.body, tag: this.tag, silent: this.silent })
                    .then(ok => fire(this, ok ? 'show' : 'error'), () => fire(this, 'error'));
            }
            static get permission() { return state; }
            static get maxActions() { return 0; }
            static requestPermission(callback) {
                const p = send({ op: 'request' }).then(v => (state = v), () => state);
                if (typeof callback === 'function') p.then(callback);
                return p;
            }
            close() { if (live.delete(this.__id)) { send({ op: 'close', id: this.__id }); fire(this, 'close'); } }
        }
        Object.defineProperty(window, 'Notification', { value: Notification, writable: true, configurable: true });
        if (window.ServiceWorkerRegistration) {
            ServiceWorkerRegistration.prototype.showNotification = function(title, options) {
                if (state !== 'granted') return Promise.reject(new TypeError('No permission to show notifications'));
                new Notification(title, options); return Promise.resolve();
            };
        }
        try {
            const query = navigator.permissions.query.bind(navigator.permissions);
            navigator.permissions.query = d => d && d.name === 'notifications'
                ? Promise.resolve({ name: 'notifications', state: state === 'default' ? 'prompt' : state, onchange: null,
                                    addEventListener() {}, removeEventListener() {} })
                : query(d);
        } catch (e) {}
        // The app reports a click and a changed answer.
        Object.defineProperty(window, '__vegaNotifyEvent', { value: (id, type) => {
            if (type === 'state') { state = id; return; }
            const n = live.get(id); if (!n) return;
            if (type === 'click') { try { window.focus(); } catch (e) {} }
            fire(n, type); if (type === 'close') live.delete(id);
        } });
    })();
    """

    /// Vega's own script for writing not yet sent, telling through this one's queue.
    private static let unsentText: String = {
        let file = Bundle.module.url(forResource: "unsent-text", withExtension: "js", subdirectory: "Resources")
        return (file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")
            .replacingOccurrences(of: "webkit.messageHandlers.vegaUnsentText.postMessage({ frame, dirty })", with: "tell({ op: 'unsent', frame, dirty })")
    }()

    /// The same script for a Chromium page's main frame, which has no WebKit handler: its port is a queue the helper
    /// takes requests from and answers. It carries the page's own print too, a video Chromium cannot play, and the page's ground. Nothing named webkit appears, so sites do not take Chromium for Safari.
    public static let chromiumSource = """
    (() => {
        const watch = tell => {
            \(unsentText)
            // Whether the page used a zoom key itself; Vega zooms when it did not. First in line, so nothing stops it.
            window.addEventListener('keydown', e => {
                if (e.isTrusted && e.metaKey && !e.ctrlKey && !e.altKey && ['+', '=', '-', '_', '0'].includes(e.key))
                    setTimeout(() => tell({ op: 'zoom', used: e.defaultPrevented }));
            }, true);
            // Whether a sideways swipe is left for Back and Forward, as in Chrome: not when something under it scrolls that way, or
            // the page keeps it (Figma, a map).
            let lastSwipe = 0;
            window.addEventListener('wheel', e => {
                if (!e.isTrusted || e.ctrlKey || Math.abs(e.deltaX) <= 2 * Math.abs(e.deltaY) || e.timeStamp - lastSwipe < 60) return;
                lastSwipe = e.timeStamp;
                const right = e.deltaX > 0;
                const kept = e.composedPath().some(n => {
                    if (!(n instanceof Element)) return false;
                    const style = getComputedStyle(n), root = n === document.scrollingElement, room = n.scrollWidth - n.clientWidth;
                    if (!root && !/auto|scroll/.test(style.overflowX)) return false;
                    if (style.overscrollBehaviorX !== 'auto') return true;
                    if (room <= 1 || (root && style.overflowX === 'hidden')) return false;
                    const first = style.direction === 'rtl' ? -room : 0;
                    return right ? n.scrollLeft < first + room - 1 : n.scrollLeft > first + 1;
                });
                setTimeout(() => tell({ op: 'swipe', right, free: !kept && !e.defaultPrevented }));
            }, { capture: true, passive: true });
        };
        // The page's own print: Chrome's preview opens in a window nobody sees and holds the page for good.
        // shortcut: a frame prints the whole page, until Chromium can make a PDF of one frame.
        if (window.top !== window) {
            window.print = () => { try { window.top.print(); } catch (e) {} };
            return watch(vegaFrame => window.top.postMessage({ vegaFrame }, '*'));
        }
        let next = 0, wake = null; const waiting = new Map(), queue = [];
        Object.defineProperty(globalThis, '__vegaNotifyNext', { value: () =>
            queue.length ? Promise.resolve(queue.shift()) : new Promise(done => { wake = done; }) });
        Object.defineProperty(globalThis, '__vegaNotifyReply', { value: (id, value) => {
            const done = waiting.get(id); waiting.delete(id); if (done) done(value); } });
        const vegaNotifyPort = { postMessage: msg => new Promise(done => {
            const id = ++next; waiting.set(id, done);
            const item = JSON.stringify({ id, msg });
            if (wake) { const w = wake; wake = null; w(item); } else queue.push(item);
        }) };
        for (const on of [true, false]) document.addEventListener(on ? 'vega-reader-on' : 'vega-reader-off', () => vegaNotifyPort.postMessage({ op: 'reader', on }));
        window.print = () => { vegaNotifyPort.postMessage({ op: 'print' }); };
        watch(news => vegaNotifyPort.postMessage(news));
        // What a frame says of its own keys and swipes. First in line, so the page never sees it.
        window.addEventListener('message', e => {
            const news = e.data && e.data.vegaFrame;
            if (!news) return;
            e.stopImmediatePropagation();
            if (news.op === 'zoom') vegaNotifyPort.postMessage({ op: 'zoom', used: news.used === true });
            if (news.op === 'unsent') vegaNotifyPort.postMessage({ op: 'unsent', frame: String(news.frame), dirty: news.dirty === true });
            if (news.op === 'swipe') vegaNotifyPort.postMessage({ op: 'swipe', right: news.right === true, free: news.free === true });
        }, true);
        // What plays, for Vega's sound badge and player.
        // shortcut: the page's own videos and sound elements, not a frame's or Web Audio's; ask Chromium itself when CEF tells.
        if (typeof HTMLMediaElement !== 'undefined') {
        const media = new Set(); let said = '';
        const tell = () => {
            for (const m of media) if (!m.isConnected && m.paused) media.delete(m);
            const on = [...media].filter(m => !m.paused && !m.ended && m.readyState > 1);
            const now = { op: 'media', playing: on.length > 0, sound: on.some(m => !m.muted && m.volume > 0),
                video: on.some(m => m instanceof HTMLVideoElement), picture: !!document.pictureInPictureElement };
            if (said === (said = JSON.stringify(now))) return;
            vegaNotifyPort.postMessage(now);
        };
        const playing = e => { if (e.target instanceof HTMLMediaElement) { media.add(e.target); tell(); } };
        for (const type of ['play', 'playing', 'pause', 'ended', 'emptied', 'volumechange', 'enterpictureinpicture', 'leavepictureinpicture'])
            document.addEventListener(type, playing, true);
        // A sound that is in no document, as music sites make theirs.
        const play = HTMLMediaElement.prototype.play;
        HTMLMediaElement.prototype.play = function () {
            if (!this.isConnected && !media.has(this)) for (const type of ['playing', 'pause', 'ended', 'volumechange']) this.addEventListener(type, playing);
            return play.apply(this, arguments);
        };
        }
        // CEF leaves a page in a new process without the ground a browser gives it, so black text stood on Chrome's own dark
        // window (Google Drive after a redirect). Canvas is that ground, white or the page's dark one. Not while the body has
        // a background, which then is the whole page's.
        if (typeof CSSStyleSheet !== 'undefined' && document.adoptedStyleSheets) {
            const ground = new CSSStyleSheet();
            ground.replaceSync(':where(html){background-color:Canvas}');
            const lay = () => {
                if (!document.adoptedStyleSheets.includes(ground)) document.adoptedStyleSheets = [ground, ...document.adoptedStyleSheets];
                const body = document.body && getComputedStyle(document.body);
                ground.disabled = !!body && (body.backgroundImage !== 'none' || !/^(transparent|rgba\\(.*, 0\\))$/.test(body.backgroundColor));
            };
            lay();
            const watch = new MutationObserver(lay), attributes = { attributes: true, attributeFilter: ['class', 'style', 'data-theme'] };
            if (document.documentElement) watch.observe(document.documentElement, attributes);
            document.addEventListener('DOMContentLoaded', () => { lay(); if (document.body) watch.observe(document.body, attributes); });
            window.addEventListener('load', () => { lay(); setTimeout(lay, 1000); });
        }
        // Vega's Chromium has no H.264, HEVC or AAC, which WebKit plays. A video in sight that waits on one of them says so
        // once. Pinterest asks first and then makes no video at all.
        // shortcut: videos of the page itself, not of a frame in it; watch frames too if embedded players matter.
        if (typeof MediaSource !== 'undefined') {
        let wants = false, told = false;
        const kinds = /avc[13]|h(vc|ev)1|dvh|mp4a|mpegurl/i, asks = /(^|\\.)pinterest\\./.test(location.hostname);
        const watch = (owner, name) => {
            const can = owner[name];
            owner[name] = function (type) {
                const yes = can.apply(this, arguments);
                if (!yes && kinds.test(type)) { wants = true; if (asks) later(); }
                return yes;
            };
        };
        watch(MediaSource, 'isTypeSupported');
        watch(HTMLMediaElement.prototype, 'canPlayType');
        const inSight = v => { const b = v.getBoundingClientRect();
            return b.width >= 200 && b.height >= 100 && b.bottom > 0 && b.top < innerHeight; };
        // One nobody played counts only when it is what the page is about, not an ad in a corner.
        const big = v => { const b = v.getBoundingClientRect(); return b.width * b.height > innerWidth * innerHeight / 4; };
        const look = () => {
            const videos = [...document.querySelectorAll('video')];
            if (told || videos.some(v => v.readyState > 1)) return;
            const stuck = videos.some(v => (big(v) || navigator.userActivation.hasBeenActive) && inSight(v)
                && (wants || (v.error && v.error.code === 4) || v.networkState === 3));
            if (!stuck && !(wants && asks)) return;
            told = true;
            vegaNotifyPort.postMessage({ op: 'video' });
        };
        const later = () => setTimeout(look, 3000);
        for (const type of ['error', 'play']) document.addEventListener(type, e => {
            if (e.target instanceof HTMLMediaElement || e.target instanceof HTMLSourceElement) later(); }, true);
        // A click on one that then never starts, without a word (Twitch).
        document.addEventListener('click', e => { if (wants && [...document.querySelectorAll('video')].some(v => { const b = v.getBoundingClientRect();
            return e.clientX > b.left && e.clientX < b.right && e.clientY > b.top && e.clientY < b.bottom; })) later(); }, true);
        }
    """ + source.replacingOccurrences(of: "window.webkit.messageHandlers.vegaNotify", with: "vegaNotifyPort") + "\n})();\n"
}

/// The tab's side. Only the top frame of the page the tab shows is heard, and its origin is WebKit's, not the page's word.
final class WebNotificationBridge: NSObject, WKScriptMessageHandlerWithReply {
    static let name = "vegaNotify"
    private weak var session: PageSession?
    init(_ session: PageSession) { self.session = session }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        MainActor.assumeIsolated {
            let origin = message.frameInfo.securityOrigin
            guard let session, message.frameInfo.isMainFrame, origin.protocol == "https", !origin.host.isEmpty,
                  let body = message.body as? [String: Any], let op = body["op"] as? String else {
                return replyHandler("denied", nil)
            }
            session.notificationMessage(op, body, host: origin.host, reply: replyHandler)
        }
    }
}

extension PageSession {
    /// No one is asked from a private window, a reader or an agent's page.
    private var mayNotify: Bool { !isPrivate && !isQuiet && !isAgentPage }

    private func notificationPolicy(_ host: String) -> SiteNotificationPolicy {
        mayNotify ? (controller?.settings.notificationPolicy(for: host) ?? .block) : .block
    }

    static func notificationState(_ policy: SiteNotificationPolicy) -> String {
        switch policy {
        case .ask: return "default"
        case .allow, .quiet: return "granted"
        case .block: return "denied"
        }
    }

    func notificationMessage(_ op: String, _ body: [String: Any], host: String, reply: @escaping (Any?, String?) -> Void) {
        let policy = notificationPolicy(host)
        switch op {
        case "state":
            reply(Self.notificationState(policy), nil)
        case "request":
            // Asked once per site: an answer stands, and a page cannot stack questions.
            guard policy == .ask, notificationAskReplies.count < 8 else { return reply(Self.notificationState(policy), nil) }
            notificationAsk = host
            notificationAskReplies.append(reply)
        case "show":
            guard policy == .allow || policy == .quiet, let id = body["id"] as? Int else { return reply(false, nil) }
            WebNotificationCenter.shared.post(
                from: self, host: host, id: id,
                // Cut here too: a page can write to the handler without Vega's script.
                title: String((body["title"] as? String ?? "").prefix(256)), body: String((body["body"] as? String ?? "").prefix(1024)),
                tag: String((body["tag"] as? String ?? "").prefix(128)), quiet: policy == .quiet || body["silent"] as? Bool == true)
            reply(true, nil)
        case "close":
            if let id = body["id"] as? Int { WebNotificationCenter.shared.remove(from: self, id: id) }
            reply(nil, nil)
        default:
            reply(nil, nil)
        }
    }

    /// The person's answer to the question under the address bar; nil when it was closed unanswered.
    public func answerNotificationAsk(_ policy: SiteNotificationPolicy?) {
        guard let host = notificationAsk else { return }
        if let policy { controller?.settings.setNotificationPolicy(policy, for: host) }
        if policy == .allow || policy == .quiet { WebNotificationCenter.shared.authorize() }
        let state = Self.notificationState(policy ?? .ask)
        notificationAsk = nil
        notificationAskReplies.forEach { $0(state, nil) }
        notificationAskReplies = []
    }

    /// A Chromium page's notification script, from its main frame; `url` is the helper's word for the page, not the page's.
    public func chromiumNotification(_ body: [String: Any], url: URL, reply: @escaping (Any?) -> Void) {
        guard url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty, let op = body["op"] as? String else {
            return reply("denied")
        }
        notificationMessage(op, body, host: host) { value, _ in reply(value) }
    }

    /// Tells the page its answer changed in Site Controls or Settings.
    public func notificationChoiceChanged() {
        guard let host = url.host else { return }
        let state = Self.notificationState(notificationPolicy(host))
        tellNotificationScript("window.__vegaNotifyEvent && __vegaNotifyEvent(\(state.debugDescription), 'state')")
    }

    func notificationEvent(_ id: Int, _ type: String) {
        tellNotificationScript("window.__vegaNotifyEvent && __vegaNotifyEvent(\(id), '\(type)')")
    }

    private func tellNotificationScript(_ expression: String) {
        if let chromium { return chromium.runInPage(expression) }
        webView?.evaluateJavaScript(expression, in: nil, in: .page, completionHandler: nil)
    }
}

/// Posts a site's notification to macOS and brings its tab forward when one is clicked.
@MainActor
public final class WebNotificationCenter {
    public static let shared = WebNotificationCenter()
    nonisolated static let prefix = "vega-web\n"
    private let center = UNUserNotificationCenter.current()
    private var pages: [String: (session: WeakSession, id: Int)] = [:]
    /// Shows the tab: set by the app.
    public var open: ((UUID) -> Void)?

    func authorize() {
        center.getNotificationSettings { [center] settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    /// One line: the site's title, then its message, with the site's icon beside it. A tag replaces the earlier one.
    func post(from session: PageSession, host: String, id: Int, title: String, body: String, tag: String, quiet: Bool) {
        let key = tag.isEmpty ? String(id) : "tag:" + tag
        let identifier = Self.prefix + session.itemID.uuidString + "\n" + key
        let content = UNMutableNotificationContent()
        // From a locked space only the site shows: its message could be what the lock hides.
        let locked = session.controller?.isLocked(item: session.itemID) == true
        content.title = locked ? host : [title, body].filter { !$0.isEmpty }.joined(separator: " · ")
        if content.title.isEmpty { content.title = host }
        content.threadIdentifier = host
        content.userInfo = ["quiet": quiet]
        if quiet { content.interruptionLevel = .passive } else { content.sound = .default }
        if let attachment = icon(for: session) { content.attachments = [attachment] }
        pages[identifier] = (WeakSession(session), id)
        if pages.count > 200 { pages = pages.filter { $0.value.session.page != nil } }
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    func remove(from session: PageSession, id: Int) {
        let ids = pages.filter { $0.value.session.page === session && $0.value.id == id }.map(\.key)
        ids.forEach { pages[$0] = nil }
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Ours, and whether it came quietly; nil when another part of the app posted it.
    public nonisolated static func isQuiet(_ notification: UNNotification) -> Bool? {
        guard notification.request.identifier.hasPrefix(prefix) else { return nil }
        return notification.request.content.userInfo["quiet"] as? Bool ?? false
    }

    /// A click shows the tab and tells the page; a dismissal tells the page. False when it is not ours.
    public func respond(_ identifier: String, clicked: Bool) -> Bool {
        guard identifier.hasPrefix(Self.prefix) else { return false }
        let entry = pages.removeValue(forKey: identifier)
        // The tab opens even when its page was put to sleep since; only a live page hears of it.
        if clicked, let itemID = UUID(uuidString: String(identifier.dropFirst(Self.prefix.count).prefix(36))) { open?(itemID) }
        if let entry, let page = entry.session.page { page.notificationEvent(entry.id, clicked ? "click" : "close") }
        return true
    }

    /// The site's icon as a file, since macOS takes attachments only from disk. The file is moved by macOS.
    private func icon(for session: PageSession) -> UNNotificationAttachment? {
        #if canImport(AppKit)
        guard let image = FaviconCache.shared.image(forPage: session.url),
              let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return nil }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("vega-notify-\(UUID().uuidString).png")
        guard (try? png.write(to: file)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "icon", url: file)
        #else
        return nil
        #endif
    }
}

struct WeakSession {
    weak var page: PageSession?
    init(_ page: PageSession) { self.page = page }
}
