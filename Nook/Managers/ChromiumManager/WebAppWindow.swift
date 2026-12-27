// Licensed under GPL-3.0. See LICENSE.
//
// FORK: installing a site as an app (a web app), and the window it opens in. Chromium's own Install asks in a window
// nobody sees and lacks the part that makes the Mac app, so a site waited for good.

import AppKit
import NookDesign
import NookSettings
import NookUI
import NookWeb
import SwiftUI

@MainActor
final class WebAppWindow: NSObject, NSWindowDelegate {
    private static var open: [String: WebAppWindow] = [:]
    private static var asking = false
    private static let owner = Bundle.main.bundleIdentifier ?? "com.vega.browser"
    /// The web app window the person is in.
    static var front: WebAppWindow? { open.values.first { $0.window.isKeyWindow } }

    let page: PageSession
    private let window: NSWindow
    private let id: String
    private weak var browser: BrowserManager?

    // MARK: Installing

    static func isInstalled(_ url: URL, for session: PageSession) -> Bool {
        // A private window installs nothing, so its pages are never offered it.
        session.isPrivate || session.isAgentPage || WebApp.installed(by: owner).contains { $0.contains(url) }
    }

    /// The site's Install: Vega asks, then makes the app. True once it is there.
    static func install(from page: ChromiumTabPage, at url: URL) async -> Bool {
        guard !asking, let session = page.session, !isInstalled(url, for: session), let profile = session.profile,
              page.view.window?.isVisible == true, let browser = session.controller?.sessionDelegate as? BrowserManager else { return false }
        asking = true
        defer { asking = false }
        guard let manifest = await page.manifest(), let app = WebApp(manifest: manifest.content, at: manifest.file, page: url, profile: profile.id) else { return false }
        let icon = await picture(WebApp.icon(in: manifest.content, at: manifest.file))
        guard page.session?.url.host == url.host else { return false }  // It went elsewhere meanwhile.
        let yes = await withCheckedContinuation { answer in
            let decide = ResumeOnce(fallback: false) { answer.resume(returning: $0) }
            show(WebAppDialog(title: "Install \(app.name)?", detail: url.host ?? "", icon: icon, no: "Cancel", yes: "Install") { yes in
                browser.closeDialog()
                decide(yes)
            }, in: browser)
        }
        guard yes else { return false }
        do { try app.write(icon: icns(icon), owner: owner) } catch {
            let alert = VegaAlert()
            alert.messageText = "Couldn\u{2019}t install \(app.name)"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return false
        }
        show(WebAppDialog(title: "\(app.name) is installed", detail: "Find it in Applications", icon: icon, no: "Done", yes: "Open") { yes in
            browser.closeDialog()
            if yes { show(app, in: browser) }
        }, in: browser)
        return true
    }

    private static func show(_ dialog: WebAppDialog, in browser: BrowserManager) {
        browser.showDialog { DialogCard { dialog } }
    }

    /// The site's picture on the Mac's icon shape, or Vega's own icon. Fetched without cookies.
    private static func picture(_ url: URL?) async -> NSImage {
        var request = url.map { URLRequest(url: $0, timeoutInterval: 10) }
        request?.httpShouldHandleCookies = false
        var found: NSImage?
        if let request, let (data, _) = try? await URLSession.shared.data(for: request), data.count < 5_000_000 { found = NSImage(data: data) }
        guard let found, found.isValid else { return NSImage(named: "nook-logo-1024") ?? NSImage() }
        // Apple's grid: a tile of 824 in 1024, with the picture inside it.
        return NSImage(size: CGSize(width: 1024, height: 1024), flipped: false) { all in
            let tile = all.insetBy(dx: 100, dy: 100)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185).fill()
            let side = tile.insetBy(dx: 92, dy: 92), scale = min(side.width / found.size.width, side.height / found.size.height)
            let size = CGSize(width: found.size.width * scale, height: found.size.height * scale)
            found.draw(in: CGRect(x: all.midX - size.width / 2, y: all.midY - size.height / 2, width: size.width, height: size.height))
            return true
        }
    }

    private static func icns(_ image: NSImage) throws -> Data {
        let data = NSMutableData()
        let sizes = [1024, 512, 256, 128, 32, 16]
        guard let file = CGImageDestinationCreateWithData(data, "com.apple.icns" as CFString, sizes.count, nil) else { throw CocoaError(.fileWriteUnknown) }
        for size in sizes {
            guard let bitmap = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: false)
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(in: CGRect(x: 0, y: 0, width: size, height: size))
            NSGraphicsContext.restoreGraphicsState()
            if let picture = bitmap.makeImage() { CGImageDestinationAddImage(file, picture, nil) }
        }
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }

    // MARK: The window

    /// What the app in Applications asks for.
    static func open(id: String, in browser: BrowserManager) {
        if let app = WebApp.installed(by: owner).first(where: { $0.id == id }) { show(app, in: browser) }
    }

    private static func show(_ app: WebApp, in browser: BrowserManager) {
        if let there = open[app.id] {
            there.window.makeKeyAndOrderFront(nil)
        } else {
            // Its profile, else (a space deleted since) the one in front. A locked one is first opened in the browser.
            guard let profile = browser.tabs.allSpaceProfiles.first(where: { $0.id == app.profile }) ?? browser.currentProfile else { return }
            guard !ProfileLock.shared.isLocked(profile.id) else { return _ = browser.openBrowserWindow().map(browser.activateBrowserWindow) }
            open[app.id] = WebAppWindow(app, profile: profile, browser: browser)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private init(_ app: WebApp, profile: Profile, browser: BrowserManager) {
        id = app.id
        self.browser = browser
        page = browser.tabs.openDetached(url: app.start, profile: profile, in: browser.windowRegistry?.mostRecentRegularWindow, webApp: true)
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 760), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = app.name
        window.setUpAsPageWindow()
        window.contentView = NSHostingView(rootView: WebAppView(app: app, page: page, profile: profile.id, close: { [weak window] in window?.close() })
            .vegaText()
            .environmentObject(browser)
            .environment(browser.tabs)
            .environment(\.nookSettings, browser.nookSettings ?? NookSettingsService()))
        window.contentMinSize = CGSize(width: 480, height: 320)
        window.center()
        window.setFrameAutosaveName("WebApp-\(app.id)")
        window.delegate = self
        page.onClose = { [weak window] in window?.close() }
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        browser?.tabs.endDetached(page)
        Self.open[id] = nil
    }
}

private struct WebAppView: View {
    let app: WebApp
    let page: PageSession
    let profile: UUID
    let close: () -> Void

    /// Its name on its own pages. Anywhere else the site's address, so another site never passes for the app.
    private var title: String { app.contains(page.url) ? app.name : page.url.nookDisplayHost ?? page.url.absoluteString }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title).font(NookDesign.Font.body).lineLimit(1).truncationMode(.head).padding(.horizontal, 96)
                HStack(spacing: NookDesign.Spacing.xs) {
                    Spacer()
                    Button("Go Back", nookIcon: "chevron.backward") { page.goBack() }.disabled(!page.canGoBack).vegaHelp("Go Back")
                    Button("Reload", nookIcon: "arrow.clockwise") { page.refresh() }.vegaHelp("Reload")
                }
                .nookSidebarIconButtons(size: 28)
            }
            .padding(.horizontal, NookDesign.Spacing.sm)
            .frame(height: 32)  // The window buttons are centred in it.
            ZStack {
                // Made again when the page goes to Chromium, as in Peek.
                DetachedPageHost(page: page, cornerRadius: NookDesign.Tab.radius).id("\(page.itemID) \(page.chromium != nil)")
                LoadErrorView(session: page).clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                BlockedPageView(session: page)
                TranslationTaskHost(session: page)
                if let webView = page.webView {
                    PageLoadBar(page: page, webView: webView, tint: NookDesign.Surface.accent)
                        .padding(.horizontal, NookDesign.Tab.radius)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .padding([.horizontal, .bottom], NookDesign.Spacing.sm)
        }
        .background(.vegaPanel)
        .ignoresSafeArea()
        .onChange(of: ProfileLock.shared.isLocked(profile)) { _, locked in if locked { close() } }
    }
}

private struct WebAppDialog: View {
    let title: String
    let detail: String
    let icon: NSImage
    let no: String
    let yes: String
    let answer: (Bool) -> Void

    var body: some View {
        VegaDialogLayout(title, detail) {
            DialogArt(image: icon)
        } content: {
        } buttons: {
            Button(no) { answer(false) }.keyboardShortcut(.cancelAction)
            Button(yes) { answer(true) }.buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction)
        }
    }
}
