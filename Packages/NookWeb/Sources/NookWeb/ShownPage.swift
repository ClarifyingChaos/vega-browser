// Licensed under GPL-3.0. See LICENSE.
#if canImport(AppKit)
import AppKit
import PDFKit
import WebKit

/// The page a tab shows, for what Vega reads from it or takes a picture of, whichever engine shows it. While Chromium
/// does, the tab's WebKit view is blank (`routeToChromium`).
@MainActor public struct ShownPage {
    public let session: PageSession
    let webView: WKWebView?

    /// `webView` is the one in the window meant; without it, the tab's own. Nil when the tab shows nothing.
    public init?(_ session: PageSession?, webView: WKWebView? = nil) {
        guard let session, session.chromium != nil || (webView ?? session.webView) != nil else { return nil }
        self.session = session
        self.webView = session.chromium == nil ? webView ?? session.webView : nil
    }

    public var view: NSView { session.chromium?.pageView ?? webView! }
    /// Points of the view to one of the page's own.
    public var scale: CGFloat { session.chromium.map { CGFloat($0.zoom) } ?? webView!.pageZoom * webView!.magnification }

    private struct NoAnswer: LocalizedError { let errorDescription: String? = "The page did not answer." }

    /// In Chromium a world of Vega's own takes the place of the page's, and a script that fails or answers nothing throws.
    @discardableResult
    public func evaluateJavaScript(_ script: String, in world: WKContentWorld? = nil) async throws -> Any? {
        guard let chromium = session.chromium else { return try await webView!.evaluateJavaScript(script, in: nil, contentWorld: world ?? .page) }
        guard let value = await chromium.evaluate(script, world: world?.name ?? "Vega") else { throw NoAnswer() }
        return value
    }

    /// `body` as a function's, with `arguments` by name; it may wait for a promise.
    public func callAsyncJavaScript(_ body: String, arguments: [String: Any], in world: WKContentWorld? = nil) async throws -> Any? {
        if let webView { return try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: world ?? .page) }
        let values = String(decoding: try JSONSerialization.data(withJSONObject: arguments), as: UTF8.self)
        let names = arguments.keys.sorted().joined(separator: ", ")
        return try await evaluateJavaScript("(async ({ \(names) }) => {\n\(body)\n})(\(values))", in: world)
    }

    /// The picture of an area of the view (all of it by default) at twice its points, a Retina display's own.
    public func picture(of area: CGRect? = nil) async throws -> NSImage {
        let area = area ?? view.bounds
        if let chromium = session.chromium {
            guard let image = await chromium.picture(of: area, wholePage: false) else { throw NoAnswer() }
            return image
        }
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        configuration.rect = area
        configuration.snapshotWidth = NSNumber(value: Double(area.width * 2))
        return try await webView!.takeSnapshot(configuration: configuration)
    }

    /// The whole scrollable page's width and height in its own points, capped so a very long page cannot exhaust memory.
    public func wholeSize() async -> CGSize {
        let size = try? await evaluateJavaScript("[document.documentElement.scrollWidth, document.documentElement.scrollHeight]") as? [Double]
        return CGSize(width: max(1, size?.first ?? view.bounds.width), height: max(1, min(size?.last ?? view.bounds.height, 16_000)))
    }

    /// The whole page. A WebKit snapshot only sees what is on screen, so WebKit gives a PDF of it to draw.
    public func wholePicture() async throws -> NSImage {
        let size = await wholeSize()
        if let chromium = session.chromium {
            guard let image = await chromium.picture(of: CGRect(origin: .zero, size: size), wholePage: true) else { throw NoAnswer() }
            return image
        }
        let configuration = WKPDFConfiguration()
        configuration.rect = CGRect(origin: .zero, size: size)
        guard let page = PDFDocument(data: try await webView!.pdf(configuration: configuration))?.page(at: 0) else { throw NoAnswer() }
        let box = page.bounds(for: .mediaBox)
        let scale = min(2, 20_000 / max(box.height, 1), 4_000 / max(box.width, 1))
        return page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox)
    }
}
#endif
