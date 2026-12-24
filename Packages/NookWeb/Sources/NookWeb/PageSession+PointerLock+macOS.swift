// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+PointerLock+macOS.swift
//  Nook
//
//  Games and 3D pages that capture the mouse.
//

#if os(macOS)
import WebKit

extension PageSession {
    /// WebKit refuses every capture unless the app answers. It asks only after a click in the focused page,
    /// and Escape always gives the mouse back.
    @objc(_webViewDidRequestPointerLock:completionHandler:)
    func webView(didRequestPointerLock webView: WKWebView, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }
}
#endif
