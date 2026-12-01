// Licensed under GPL-3.0. See LICENSE.
//
//  PopupUIDelegate.swift
//  Nook
//
//  UI delegate for extension popup webviews.
//  Includes clipboard bridge for extensions that use web Clipboard APIs.
//

import AppKit
import os
import WebKit
import NookUI

// MARK: - Popup Clipboard Handler

/// Bridges JavaScript clipboard operations to the native NSPasteboard.
/// Handles extensions that use navigator.clipboard or document.execCommand('copy')
/// instead of native messaging. (Safari-style extensions like Bitwarden use native
/// messaging, which is handled in ExtensionManager+Delegate.swift.)
class PopupClipboardHandler: NSObject, WKScriptMessageHandler {
    static let handlerName = "nookClipboard"

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        // Only the popup's own page: an iframe in it must not write the pasteboard.
        guard message.frameInfo.isMainFrame,
              ["webkit-extension", "safari-web-extension"].contains(message.frameInfo.securityOrigin.protocol),
              let text = message.body as? String, !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// JS polyfill that overrides clipboard APIs to use the native bridge.
    /// Covers extensions that use web APIs instead of native messaging.
    static let polyfillSource = """
    (function() {
        if (window.__nookClipboardInstalled) return;
        window.__nookClipboardInstalled = true;

        var bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(handlerName);
        if (!bridge) return;

        function nookCopy(text) {
            try { bridge.postMessage(text); return true; } catch(e) { return false; }
        }

        // Override navigator.clipboard.writeText
        if (navigator.clipboard) {
            var _origWrite = navigator.clipboard.writeText;
            navigator.clipboard.writeText = function(text) {
                return nookCopy(text) ? Promise.resolve()
                    : (_origWrite ? _origWrite.call(navigator.clipboard, text) : Promise.reject());
            };
        }

        // Override document.execCommand('copy') — check both selection and active textarea/input
        var _origExec = document.execCommand.bind(document);
        document.execCommand = function(cmd) {
            if (cmd === 'copy' || cmd === 'cut') {
                var text = '';
                var sel = window.getSelection();
                if (sel && sel.toString()) {
                    text = sel.toString();
                } else if (document.activeElement) {
                    var el = document.activeElement;
                    if (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT') {
                        text = el.value.substring(el.selectionStart, el.selectionEnd) || el.value;
                    }
                }
                if (text && nookCopy(text)) return true;
            }
            return _origExec.apply(document, arguments);
        };

        // Capture-phase copy event listener as fallback
        document.addEventListener('copy', function(e) {
            var text = '';
            if (document.activeElement) {
                var el = document.activeElement;
                if ((el.tagName === 'TEXTAREA' || el.tagName === 'INPUT') && el.value) {
                    text = el.value.substring(el.selectionStart, el.selectionEnd) || el.value;
                }
            }
            if (!text) {
                var sel = window.getSelection();
                if (sel) text = sel.toString();
            }
            if (text) nookCopy(text);
        }, true);
    })();
    """

    /// Install the clipboard bridge on a popup webview.
    static func install(on webView: WKWebView, retainedBy manager: ExtensionManager) {
        let handler = manager.popupClipboardHandler ?? PopupClipboardHandler()
        manager.popupClipboardHandler = handler

        let ucc = webView.configuration.userContentController
        ucc.removeScriptMessageHandler(forName: handlerName)
        ucc.add(handler, name: handlerName)

        // Inject polyfill after page loads (evaluateJavaScript for current load)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak webView] in
            webView?.evaluateJavaScript(polyfillSource, completionHandler: nil)
        }
    }
}

// MARK: - Popup UI Delegate

class PopupUIDelegate: NSObject, WKUIDelegate {
    weak var webView: WKWebView?
    /// The pop-up's `window.close()`: this delegate stands where WebKit's own did, which closed it.
    private let close: () -> Void

    #if os(macOS)
    private var menus: (any NSObjectProtocol)?
    #endif

    init(webView: WKWebView, close: @escaping () -> Void) {
        self.webView = webView
        self.close = close
        super.init()
        #if os(macOS)
        // The pop-up's view is WebKit's own, with no way into its right-click menu but this notice as one opens.
        menus = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { [weak self] note in
            MainActor.assumeIsolated { self?.draw(note.object as? NSMenu) }
        }
        #endif
    }

    #if os(macOS)
    deinit { menus.map(NotificationCenter.default.removeObserver) }

    /// A menu opening over the pop-up is drawn by Vega, with Reload Extension Popup above WebKit's items.
    @MainActor private func draw(_ menu: NSMenu?) {
        guard let menu, menu.supermenu == nil, !menu.items.isEmpty, VegaAppKitMenu.isUsed,
              let webView, let window = webView.window,
              window.convertToScreen(webView.convert(webView.bounds, to: nil)).contains(NSEvent.mouseLocation) else { return }
        let point = NSEvent.mouseLocation
        let own = VegaAppKitMenu.takeOver(menu)
        let reload = NSMenuItem(title: "Reload Extension Popup", action: #selector(reloadPopup), keyEquivalent: "")
        reload.target = self
        own.insertItem(reload, at: 0)
        own.insertItem(.separator(), at: 1)
        menu.cancelTrackingWithoutAnimation()
        DispatchQueue.main.async { VegaAppKitMenu.show(own, over: webView, at: point) }
    }
    #endif

    func webViewDidClose(_ webView: WKWebView) { close() }

    @objc private func reloadPopup() {
        guard let webView else { return }
        webView.reload()
        // Dressed again once the reload has had time to finish.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ExtensionPopupLook.dress(webView) }
    }
}
