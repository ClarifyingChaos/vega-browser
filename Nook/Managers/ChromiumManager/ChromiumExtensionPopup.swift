// Licensed under GPL-3.0. See LICENSE.
//
// An extension's pop-up over a Chromium page, in the popover WebKit's get, and its own pages in a small window. Both are
// ordinary pages of the Chromium copy: Chrome itself opens a pop-up only from its own toolbar, which a page here has not.
// shortcut: no activeTab grant, which only Chrome's own button gives; an extension with nothing more cannot read the page.

import AppKit
import NookDesign
import NookWeb

/// A page of an extension. It says its size and when it closes; its tabs and dialogs are those of the page it is over.
final class ChromiumExtensionPage: ChromiumTabPage {
    var sized: ((CGSize) -> Void)?
    var ended: (() -> Void)?
    /// Escape, in a pop-up only.
    var escaped: (() -> Void)?

    override func received(_ event: String, _ message: [String: Any]) {
        switch event {
        case "popup", "popupTab":
            super.received(event, message)
            ChromiumExtensionPopup.dismiss()
        case "layer", "dialog", "file", "scriptResult", "permissions", "drag", "dragAnswer": super.received(event, message)
        case "menu": message["editable"] as? Bool == true ? super.received(event, message) : send("menu", ["id": -1])
        case "capture": send("capture", ["allow": false].merging(message.filter { $0.key == "prompt" }) { $1 })
        case "notify":
            if let size = message["request"] as? [String: Any], let width = size["width"] as? Double, let height = size["height"] as? Double {
                sized?(CGSize(width: width, height: height))
            }
        case "closed":
            super.close()
            ended?()
        default: break
        }
    }
}

@MainActor
final class ChromiumExtensionPopup: NSObject, NSPopoverDelegate, NSWindowDelegate {
    private static var popup: ChromiumExtensionPopup?
    private static var windows: [ChromiumExtensionPopup] = []

    private let page: ChromiumExtensionPage
    private let popover = NSPopover()
    private var window: NSWindow?

    private init(_ page: ChromiumExtensionPage) { self.page = page }

    /// Where a question from an extension goes: over its pop-up or window, else nil.
    static var asking: NSWindow? { popup?.page.view.window ?? windows.last { $0.window?.isKeyWindow == true }?.window }

    /// A tab it opens takes the pop-up's place, as in Chrome.
    static func dismiss() { popup?.end() }

    /// `show` puts the popover at the extension's button.
    static func open(_ url: URL, over owner: ChromiumTabPage, show: @escaping (NSPopover, NSView) -> Void) {
        popup?.end()
        guard let page = owner.extensionPage() else { return }
        let new = ChromiumExtensionPopup(page)
        popup = new
        new.popover.behavior = .transient
        new.popover.appearance = NSAppearance(named: .darkAqua)
        new.popover.delegate = new
        page.ended = { [weak new] in new?.end() }
        page.escaped = { [weak new] in new?.end() }
        page.sized = { [weak new] size in new?.fit(size, show: show) }
        page.open(url, owner: owner.id, script: script.replacingOccurrences(of: "DRESS", with: ExtensionPopupLook.script))
        // A pop-up that never draws does not hold the button.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak new] in if let new, !new.popover.isShown, popup === new { new.end() } }
    }

    private func fit(_ size: CGSize, show: (NSPopover, NSView) -> Void) {
        guard !popover.isShown else { popover.contentSize = size; return }
        let controller = NSViewController()
        page.view.frame.size = size
        controller.view = page.view
        popover.contentViewController = controller
        popover.contentSize = size
        show(popover, page.view)
        if popover.isShown { page.view.window?.makeFirstResponder(page.view) } else { end() }
    }

    /// An extension's own page that it opens as a tab (its options, a sign-in): a window of Vega's.
    static func openWindow(_ url: URL, over owner: ChromiumTabPage) {
        guard let page = owner.extensionPage() else { return }
        let new = ChromiumExtensionPopup(page)
        windows.append(new)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = ChromiumExtensions.shared.name(of: url.host ?? "", profile: owner.profile) ?? "Extension"
        window.setUpAsPageWindow()
        window.contentView = page.view
        window.delegate = new
        new.window = window
        page.ended = { [weak new] in new?.end() }
        page.open(url, owner: nil, script: ground)
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(page.view)
    }

    func popoverDidClose(_ notification: Notification) {
        end()
    }
    func windowWillClose(_ notification: Notification) { end() }

    private func end() {
        page.ended = nil
        page.sized = nil
        page.close()
        if popover.isShown { popover.delegate = nil; popover.close() }
        if let window { window.delegate = nil; window.close() }
        window = nil
        if Self.popup === self { Self.popup = nil }
        Self.windows.removeAll { $0 === self }
    }

    /// An extension's page draws no ground of its own here: one that sets no background gets its scheme's, as in Chrome.
    private static let ground = #"""
    addEventListener('load', () => {
      const root = document.documentElement, clear = e => /rgba\(.*, 0\)$/.test(getComputedStyle(e).backgroundColor) && getComputedStyle(e).backgroundImage === 'none';
      if (clear(root) && (!document.body || clear(document.body))) root.style.backgroundColor = 'Canvas';
    }, { once: true });
    """#

    /// In the pop-up before its own scripts. OWNER is the Chrome window of the page it is over (the helper fills it in).
    private static let script = #"""
    (() => {
      if (window !== top || location.protocol !== 'chrome-extension:' || !globalThis.chrome?.tabs) return;
      const { tabs, windows, action } = chrome, owner = OWNER;
      // Chrome's "current" window, for a pop-up, is the one it was opened over.
      const answer = (promise, done) => { if (typeof done !== 'function') return promise; promise.then(done, () => done()); };
      const query = tabs.query.bind(tabs), create = tabs.create.bind(tabs), get = windows.get.bind(windows);
      const here = q => q.currentWindow || q.lastFocusedWindow || q.windowId === windows.WINDOW_ID_CURRENT;
      tabs.query = (q, done) => {
        const { currentWindow, lastFocusedWindow, windowId, ...rest } = q;
        return answer(query(here(q) ? { ...rest, windowId: owner } : q), done);
      };
      tabs.getCurrent = done => answer(Promise.resolve(undefined), done);
      const current = (info, done) => typeof info === 'function' ? answer(get(owner), info) : answer(get(owner, info ?? {}), done);
      windows.getCurrent = current;
      windows.getLastFocused = current;
      // One set since: the extension's choice for this page.
      query({ active: true, windowId: owner }).then(([tab]) => action?.getPopup?.({ tabId: tab?.id })).then(url => {
        if (url && url !== location.href && !sessionStorage.vegaPopup) { sessionStorage.vegaPopup = 1; location.replace(url); }
      }).catch(() => {});
      // Vega's dark shade for a pop-up that sets no background, as WebKit's get.
      addEventListener('load', () => { (() => { DRESS })(); }, { once: true });
      // As Chrome sizes one: as narrow as the content allows, as tall as it is then, 25 to 800 by 600.
      const size = () => {
        const root = document.documentElement, body = document.body, old = root.style.cssText;
        if (!body) return null;
        root.style.cssText += ';width:min-content!important;height:min-content!important';
        const width = Math.ceil(Math.max(root.getBoundingClientRect().width, body.scrollWidth));
        root.style.cssText = old + `;width:${width}px!important;height:min-content!important`;
        const height = Math.ceil(root.getBoundingClientRect().height);
        root.style.cssText = old;
        return { width: Math.min(Math.max(width, 25), 800), height: Math.min(Math.max(height, 25), 600) };
      };
      let last = '';
      globalThis.__vegaNotifyNext = () => new Promise(done => {
        const look = () => {
          const now = document.readyState === 'loading' ? null : JSON.stringify(size());
          if (now && now !== 'null' && now !== last) { last = now; done(now); } else setTimeout(look, 100);
        };
        look();
      });
    })();
    """#
}
