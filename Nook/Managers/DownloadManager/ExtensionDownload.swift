// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionDownload.swift
//  Nook
//
//  The downloads behind `chrome.downloads` (see ExtensionCompatDownloads): ordinary downloads, in Vega's list, marked
//  by macOS as from the internet like any other.
//

import AppKit
import NookWeb
import UniformTypeIdentifiers
import WebKit

@MainActor
final class ExtensionDownload: ExtensionCompatDownload {
    private let download: Download
    private weak var manager: DownloadManager?

    init(_ download: Download, _ manager: DownloadManager) {
        self.download = download
        self.manager = manager
    }

    var status: ExtensionCompatDownloads.Status {
        let state: ExtensionCompatDownloads.Status.State
        var error: String?
        switch download.state {
        case .completed: state = .complete
        case .failed: state = .interrupted; error = "NETWORK_FAILED"
        case .cancelled: state = .interrupted; error = "USER_CANCELED"
        default: state = .inProgress
        }
        return .init(state: state, paused: download.state == .paused, received: download.downloadedBytes ?? 0,
                     total: download.fileSize ?? 0, file: download.destinationURL?.path ?? "", error: error)
    }

    func pause() { manager?.pauseDownload(download.id) }
    func resume() { manager?.resumeDownload(download.id) }
    func cancel() { manager?.cancelDownload(download.id) }
    func reveal() {
        if let file = download.completedFile { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }
}

extension BrowserManager {
    private static let extensionDataLimit = 100 << 20

    /// A download an extension asked for, run as the page showing would run it. Never from a private window.
    func startExtensionDownload(_ request: ExtensionCompatDownloads.Request, named: String, from base: URL,
                                done: @escaping (Result<ExtensionCompatDownload, ExtensionCompatError>) -> Void) {
        func fail(_ text: String) { done(.failure(ExtensionCompatError(text))) }
        let regular = ([windowRegistry?.activeWindow] + (windowRegistry?.windows.values.map { $0 } ?? []))
            .compactMap { $0 }.first { !$0.isIncognito }
        guard let window = regular, let session = tabs.selectedSession(in: window) else {
            return fail("Open a window that is not private to download")
        }
        let origin = DownloadOrigin(session: session)
        let name = request.url.scheme?.lowercased() == "data" ? "download" : request.url.lastPathComponent

        if request.url.scheme?.lowercased() == "data" {
            guard request.url.absoluteString.utf8.count < Self.extensionDataLimit, let data = try? Data(contentsOf: request.url) else {
                return fail("This file can't be read or is too large")
            }
            let type = request.url.absoluteString.dropFirst(5).prefix { $0 != ";" && $0 != "," }
            let suggested = UTType(mimeType: String(type))?.preferredFilenameExtension.map { "\(name).\($0)" } ?? name
            var chosen: URL?
            if request.saveAs || DownloadLocation.asksEachTime {
                let panel = NSSavePanel()
                panel.nameFieldStringValue = DownloadManager.sanitizedFilename(request.path.last ?? suggested)
                panel.directoryURL = DownloadLocation.folder
                panel.message = "\(named) wants to save a file."
                guard panel.runModal() == .OK, let url = panel.url else { return fail("Download canceled by the user") }
                chosen = url
            }
            // Listed under the extension, not under the whole file written out as an address.
            guard let saved = downloadManager.saveCompletedFile(
                data, suggestedFilename: suggested, originalURL: base, from: window.window, origin: origin,
                to: chosen, under: request.path)
            else { return fail("Couldn't save the file") }
            return done(.success(ExtensionDownload(saved, downloadManager)))
        }

        guard let webView = webViewCoordinator?.getWebView(for: session.itemID, in: window.id) ?? session.webView else {
            return fail("Open a page to download")
        }
        webView.startDownload(using: URLRequest(url: request.url)) { [weak self] wk in
            guard let self else { return fail("Downloads are not available") }
            let download = self.downloadManager.addDownload(
                wk, originalURL: request.url, suggestedFilename: request.path.last ?? name,
                destinationPreference: request.saveAs ? .askUser : .automaticDownloadsFolder, origin: origin)
            download.requestedPath = request.path
            done(.success(ExtensionDownload(download, self.downloadManager)))
        }
    }
}
