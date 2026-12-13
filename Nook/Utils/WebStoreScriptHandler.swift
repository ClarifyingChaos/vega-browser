// Licensed under GPL-3.0. See LICENSE.
//
//  WebStoreScriptHandler.swift
//  Nook
//
//  Message handler for Chrome Web Store integration
//

import Foundation
import NookUI
import WebKit
import AppKit

@MainActor
final class WebStoreScriptHandler: NSObject, WKScriptMessageHandler {
    static let handlerName = "nookWebStore"

    /// The injector script and this handler live in their own content world, so scripts
    /// on a web page cannot reach `webkit.messageHandlers.nookWebStore`.
    static let contentWorld = WKContentWorld.world(name: "NookWebStore")

    private static let storeHosts: [String: ExtensionStore] = [
        "chromewebstore.google.com": .chrome,
        "chrome.google.com": .chrome,
        "microsoftedge.microsoft.com": .edge,
        "addons.mozilla.org": .firefox,
    ]

    /// The store for a URL whose host is exactly a known store host, or nil.
    static func store(for url: URL) -> ExtensionStore? {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return nil }
        return storeHosts[host]
    }

    /// AMO slugs are short and never contain a path separator; the API call escapes the rest.
    private static func isValidAMOSlug(_ slug: String) -> Bool {
        (1...200).contains(slug.count) && !slug.contains("/") && slug != "." && slug != ".."
    }

    private weak var browserManager: BrowserManager?

    init(browserManager: BrowserManager) {
        self.browserManager = browserManager
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        // Trust boundary: only the main frame of a real store page, in our isolated world.
        let origin = message.frameInfo.securityOrigin
        guard message.name == Self.handlerName,
              message.world == Self.contentWorld,
              message.frameInfo.isMainFrame,
              origin.protocol == "https",
              let store = Self.storeHosts[origin.host.lowercased()],
              let body = message.body as? [String: Any],
              let action = body["action"] as? String, action == "installExtension" || action == "checkCompatibility",
              let extensionId = body["extensionId"] as? String,
              store == .firefox ? Self.isValidAMOSlug(extensionId) : ExtensionStore.isValidExtensionID(extensionId)
        else { return }

        if action == "checkCompatibility" {
            Task { await answerCompatibility(of: extensionId, store: store, to: message.webView) }
            return
        }

        // The store page's own set, so a Separate profile installs into its own extensions.
        let session = (message.webView as? FocusableWKWebView)?.owningSession
        guard let extensionManager = session.flatMap({ ExtensionSetRegistry.shared.manager(for: $0) })
                ?? browserManager?.extensionManager(for: nil) else {
            showErrorNotification(error: ExtensionError.unsupportedOS)
            return
        }

        // Installation shows its own permission confirmation before anything is loaded.
        extensionManager.installFromWebStore(extensionId: extensionId, store: store) { [weak self] result in
            Task { @MainActor in
                let success = if case .success = result { true } else { false }
                _ = try? await message.webView?.callAsyncJavaScript(
                    "window.dispatchEvent(new CustomEvent('nookInstallComplete', { detail: { success: success, extensionId: extensionId } }));",
                    arguments: ["success": success, "extensionId": extensionId],
                    in: nil,
                    contentWorld: Self.contentWorld
                )
                switch result {
                case .success(let ext): extensionManager.showAdded(ext)
                case .failure(.cancelled): return
                case .failure(let error): self?.showErrorNotification(error: error)
                }
            }
        }
    }

    /// Answers already given this run, by store and ID, so going back to a page doesn't download it again.
    private static var fits: [String: ExtensionFit] = [:]

    /// Downloads the package as adding it would, reads what its manifest asks for and tells the page.
    /// The page learns nothing it didn't send: only the answer and the words for it go back.
    private func answerCompatibility(of extensionId: String, store: ExtensionStore, to webView: WKWebView?) async {
        let key = "\(store)/\(extensionId)"
        var fit = Self.fits[key]
        if fit == nil, let download = await Self.download(extensionId, store: store) {
            fit = await Self.manifest(inZip: download).map(ExtensionCompatibility.fit)
            try? FileManager.default.removeItem(at: download)
            Self.fits[key] = fit
        }
        let state = switch fit {
        case .works: "works"
        case .mostly: "mostly"
        case .wont: "wont"
        case nil: "unknown"
        }
        _ = try? await webView?.callAsyncJavaScript(
            "window.dispatchEvent(new CustomEvent('nookCompatibility', { detail: { extensionId, state, text } }));",
            arguments: ["extensionId": extensionId, "state": state, "text": fit.map(ExtensionCompatibility.summary) ?? ""],
            in: nil, contentWorld: Self.contentWorld)
    }

    private static func download(_ extensionId: String, store: ExtensionStore) async -> URL? {
        await withCheckedContinuation { continuation in
            WebStoreDownloader.downloadExtension(extensionId: extensionId, store: store) { result in
                continuation.resume(returning: try? result.get().file)
            }
        }
    }

    /// `manifest.json` from a package, read without unpacking the rest. Chrome allows comments in it.
    private static func manifest(inZip zip: URL) async -> [String: Any]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", zip.path, "manifest.json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = await Task.detached { pipe.fileHandleForReading.readDataToEndOfFile() }.value
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return (try? JSONSerialization.jsonObject(with: data, options: .json5Allowed)) as? [String: Any]
    }

    private func showErrorNotification(error: Error) {
        let alert = VegaAlert.couldNotAdd(error.localizedDescription)
        if let window = NSApp.keyWindow {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
