// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionCompatDownloads.swift
//  Nook
//
//  `chrome.downloads`, which WebKit lacks. An extension starts downloads into the Downloads folder and sees only the
//  ones it started: no history, nothing else's files, and no opening or deleting what arrived. Foundation and WebKit
//  only; the app supplies the downloads themselves.
//

import Foundation
import WebKit

/// One download an extension started, as the app runs it.
@MainActor
protocol ExtensionCompatDownload: AnyObject {
    var status: ExtensionCompatDownloads.Status { get }
    func pause()
    func resume()
    func cancel()
    /// Shows the finished file in Finder.
    func reveal()
}

@MainActor
final class ExtensionCompatDownloads: ExtensionCompatAPI {
    let name = "downloads"
    let permission: String? = "downloads"
    private weak var bridge: ExtensionCompatBridge?

    struct Request: Equatable {
        let url: URL
        /// A path inside Downloads as its parts, empty when the server or address names the file.
        var path: [String] = []
        var saveAs = false
    }

    struct Status: Equatable {
        enum State: String { case inProgress = "in_progress", complete, interrupted }
        var state: State
        var paused = false
        var received: Int64 = 0
        var total: Int64 = 0
        /// The file's full path, once known.
        var file = ""
        /// Chrome's reason for an interrupted download.
        var error: String?
    }

    /// Starts a download for the extension. The app supplies it.
    var start: (Request, WKWebExtensionContext, @escaping (Result<ExtensionCompatDownload, ExtensionCompatError>) -> Void) -> Void
        = { _, _, done in done(.failure(ExtensionCompatError("Downloads are not available"))) }
    var showFolder: () -> Void = {}
    /// Runs a closure once after a delay.
    var after: (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    @MainActor private final class Item {
        let download: ExtensionCompatDownload
        let url: URL
        let started = Date()
        var told: Status
        init(_ download: ExtensionCompatDownload, _ url: URL) {
            self.download = download
            self.url = url
            told = download.status
        }
    }
    /// Each extension's own downloads, by its context identifier and then by the number it knows them by.
    private var items: [String: [Int: Item]] = [:]
    private var contexts: [String: WKWebExtensionContext] = [:]
    private var lastID = 0
    private var watching = false
    private static let limit = 500

    init(bridge: ExtensionCompatBridge) { self.bridge = bridge }

    // MARK: - Request

    /// Chrome's options, held to what Vega allows. A file name stays inside Downloads and never hides itself.
    static func request(_ options: Any?) -> Result<Request, ExtensionCompatError> {
        func refuse(_ text: String) -> Result<Request, ExtensionCompatError> { .failure(ExtensionCompatError(text)) }
        guard let options = options as? [String: Any], let text = options["url"] as? String, let url = URL(string: text),
              let scheme = url.scheme?.lowercased()
        else { return refuse("Invalid URL") }
        guard ["http", "https", "data"].contains(scheme) else { return refuse("Only web and data addresses can be downloaded") }
        if let method = options["method"] as? String, method.uppercased() != "GET" { return refuse("Only GET downloads are supported") }
        guard options["body"] == nil, (options["headers"] as? [Any])?.isEmpty != false else {
            return refuse("Custom headers and bodies are not supported")
        }
        var request = Request(url: url, saveAs: options["saveAs"] as? Bool == true)
        if let name = options["filename"] as? String, !name.isEmpty {
            let parts = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            // An empty part is a leading, doubled or trailing slash; a leading dot is a hidden file or a way up.
            guard parts.count <= 8, parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains(":") }) else {
                return refuse("Invalid filename")
            }
            request.path = parts
        }
        return .success(request)
    }

    /// The folder a requested path names under `root`, made if needed: every part but the last, which is the file.
    /// `root` itself when there is none, or when a folder on the way is a link leading out of it.
    static func folder(for path: [String], in root: URL) -> URL {
        guard path.count > 1 else { return root }
        let folder = path.dropLast().reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
        func isInside(_ url: URL) -> Bool { (url.resolvingSymlinksInPath().path + "/").hasPrefix(root.resolvingSymlinksInPath().path + "/") }
        // Checked on the part that exists before anything is made, and again once it all does.
        var existing = folder
        while !FileManager.default.fileExists(atPath: existing.path), existing.path.count > root.path.count { existing.deleteLastPathComponent() }
        guard isInside(existing), (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
              isInside(folder)
        else { return root }
        return folder
    }

    // MARK: - Calls

    func call(_ method: String, _ arguments: [Any], from context: WKWebExtensionContext,
              reply: @escaping (Result<Any?, ExtensionCompatError>) -> Void) {
        let key = context.uniqueIdentifier
        func own(_ body: (Item) -> Void) {
            guard let id = arguments.first as? Int, let item = items[key]?[id] else {
                return reply(.failure(ExtensionCompatError("Invalid download id")))
            }
            body(item)
            reply(.success(nil))
        }
        switch method {
        case "download":
            switch Self.request(arguments.first) {
            case .failure(let error): reply(.failure(error))
            case .success(let request):
                guard (items[key]?.count ?? 0) < Self.limit else { return reply(.failure(ExtensionCompatError("Too many downloads"))) }
                start(request, context) { [weak self, weak context] result in
                    guard let self, let context else { return }
                    switch result {
                    case .failure(let error): reply(.failure(error))
                    case .success(let download):
                        self.lastID += 1
                        let id = self.lastID
                        let item = Item(download, request.url)
                        self.items[key, default: [:]][id] = item
                        self.contexts[key] = context
                        reply(.success(id))
                        self.bridge?.emit("downloads.onCreated", [self.describe(id, item)], to: context)
                        // What was already finished when it started is told as a change, as a download in Chrome is.
                        item.told = Status(state: .inProgress)
                        self.watch()
                    }
                }
            }
        case "search": reply(.success(search(arguments.first as? [String: Any] ?? [:], key)))
        case "pause": own { $0.download.pause() }
        case "resume": own { $0.download.resume() }
        case "cancel": own { $0.download.cancel() }
        case "show": own { $0.download.reveal() }
        case "showDefaultFolder":
            showFolder()
            reply(.success(nil))
        case "erase":
            // Forgotten by this list only: Vega's own list and the files stay.
            let ids = search(arguments.first as? [String: Any] ?? [:], key).compactMap { $0["id"] as? Int }
            ids.forEach {
                items[key]?[$0] = nil
                bridge?.emit("downloads.onErased", [$0], to: context)
            }
            reply(.success(ids))
        // Chrome's own download shelf, which Vega does not have.
        case "setShelfEnabled", "setUiOptions": reply(.success(nil))
        default: reply(.failure(ExtensionCompatError("downloads.\(method) is not supported by Vega")))
        }
    }

    func contextUnloaded(_ context: WKWebExtensionContext) {
        items[context.uniqueIdentifier] = nil
        contexts[context.uniqueIdentifier] = nil
    }

    private func search(_ query: [String: Any], _ key: String) -> [[String: Any]] {
        let found = (items[key] ?? [:]).sorted { $0.key > $1.key }
            .filter { id, item in
                (query["id"] as? Int).map { $0 == id } != false
                    && (query["url"] as? String).map { $0 == item.url.absoluteString } != false
                    && (query["state"] as? String).map { $0 == item.download.status.state.rawValue } != false
            }
            .map { describe($0.key, $0.value) }
        let limit = query["limit"] as? Int ?? 0
        return limit > 0 ? Array(found.prefix(limit)) : found
    }

    private func describe(_ id: Int, _ item: Item) -> [String: Any] {
        let status = item.download.status
        var result: [String: Any] = [
            "id": id, "url": item.url.absoluteString, "finalUrl": item.url.absoluteString, "filename": status.file,
            "state": status.state.rawValue, "paused": status.paused, "canResume": status.paused, "danger": "safe",
            "incognito": false, "exists": !status.file.isEmpty, "mime": "", "referrer": "",
            "bytesReceived": status.received, "totalBytes": status.total, "fileSize": status.total,
            "startTime": ISO8601DateFormatter().string(from: item.started),
        ]
        if let error = status.error { result["error"] = error }
        return result
    }

    // MARK: - Changes

    /// While a download runs, tells its extension what changed. Nothing runs when none does.
    private func watch() {
        guard !watching else { return }
        watching = true
        after(0.5) { [weak self] in self?.report() }
    }

    func report() {
        watching = false
        var running = false
        for (key, own) in items {
            guard let context = contexts[key] else { continue }
            for (id, item) in own {
                let now = item.download.status
                if now.state == .inProgress { running = true }
                if let change = Self.change(id, from: item.told, to: now) { bridge?.emit("downloads.onChanged", [change], to: context) }
                item.told = now
            }
        }
        if running { watch() }
    }

    /// Chrome's `onChanged` delta: only what differs, and progress alone is not a change.
    static func change(_ id: Int, from old: Status, to new: Status) -> [String: Any]? {
        var change: [String: Any] = [:]
        if old.state != new.state { change["state"] = ["previous": old.state.rawValue, "current": new.state.rawValue] }
        if old.paused != new.paused { change["paused"] = ["previous": old.paused, "current": new.paused] }
        if old.file != new.file { change["filename"] = ["previous": old.file, "current": new.file] }
        if let error = new.error, old.error != error { change["error"] = ["current": error] }
        guard !change.isEmpty else { return nil }
        change["id"] = id
        return change
    }
}
