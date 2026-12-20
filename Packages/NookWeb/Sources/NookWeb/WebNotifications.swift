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

    /// The same script for a Chromium page's main frame, which has no WebKit handler: its port is a queue the helper
    /// takes requests from and answers. It carries the page's own print too. Nothing named webkit appears, so sites do not take Chromium for Safari.
    public static let chromiumSource = """
    (() => {
        // The page's own print: Chrome's preview opens in a window nobody sees and holds the page for good.
        // shortcut: a frame prints the whole page, until Chromium can make a PDF of one frame.
        if (window.top !== window) { window.print = () => { try { window.top.print(); } catch (e) {} }; return; }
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
        window.print = () => { vegaNotifyPort.postMessage({ op: 'print' }); };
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
