// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+Reader.swift
//  NookWeb
//
//  FORK: reader view. Mozilla's Readability (Apache 2.0, in Resources/page-reader.js) pulls the article out
//  of a copy of the page, and the script lays it over the page in a closed shadow root. The page itself is
//  untouched, so Back, Forward and reload behave as they do for any page. The script and its handler live in
//  the NookReader world, so the page can neither read nor drive them.
//

import Foundation
import WebKit

extension PageSession {
    static let readerWorld = WKContentWorld.world(name: "NookReader")
    static let readerHandlerName = "nookReader"

    private static let readerScript: String = {
        guard let url = Bundle.module.url(forResource: "page-reader", withExtension: "js", subdirectory: "Resources"),
              let source = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        return source
    }()

    /// An ordinary web page that is not a PDF.
    public var canShowReader: Bool {
        guard !isDisplayingPDF, let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// The one entry point for menus and the address bar. The page knows whether the reader is open: it may have been closed
    /// there. A page with no article in it stays as it is.
    public func toggleReader() {
        guard canShowReader, !Self.readerScript.isEmpty, let page = ShownPage(self, webView: primaryWebView) else { return }
        let body = Self.readerScript + "\nconst reader = window.__nookReader; reader.active() ? reader.hide() : reader.show(); return reader.active();"
        Task { isReaderActive = (try? await page.callAsyncJavaScript(body, arguments: [:], in: Self.readerWorld)) as? Bool ?? false }
    }
}
