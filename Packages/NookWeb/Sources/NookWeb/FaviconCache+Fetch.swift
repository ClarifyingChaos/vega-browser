// Licensed under GPL-3.0. See LICENSE.
//
//  FaviconCache+Fetch.swift
//  NookWeb
//
//  Fetching icons for items with no live page (unloaded favorites and pinned tabs), and
//  choosing the sharpest icon a site offers. Every request goes through `URLSession.cookieless`.
//

#if os(macOS)
import Foundation
import SwiftSoup
import AppKit
import NookBlocker

extension FaviconCache {
    /// Stored icons are scaled down to this many pixels on the long edge: sharp at tile size on
    /// a 2x display, and 200 of them stay small in memory.
    static let maxStoredEdge: CGFloat = 128

    /// The cached icon for the page at `url` (its own, else its site's), fetched and stored when missing, older than
    /// `maxAge`, or only borrowed from the site. Nil when the site offers none. Concurrent calls for one page share one request.
    public func loadOrFetch(for url: URL) async -> PlatformImage? {
        guard let key = Self.pageKey(for: url) else { return nil }
        let entry = await cachedEntry(forPage: url)
        let cached = entry?.image
        if let entry, isSettled(entry.key, for: url), !(await isStale(entry.key)) { return cached }
        // A background fetch for a row nobody opened: public https hosts only, so launching never
        // contacts a router page or a dev server, and a site with no icon is not retried for a day.
        // A favorite saved as http:// asks for its icon over https: the icon is the same, and the request stays private.
        var url = url
        if url.scheme?.lowercased() == "http", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.scheme = "https"
            if parts.port == 80 { parts.port = nil }
            url = parts.url ?? url
        }
        guard Self.isPublicHTTPS(url), await FaviconFetches.shared.begin(key) else { return cached }
        defer { Task { await FaviconFetches.shared.end(key) } }
        guard let fresh = await Self.bestIcon(for: url) else {
            await FaviconFetches.shared.markFailed(key)
            return cached
        }
        let stored = store(fresh, forPage: url)
        return stored.flatMap { image(for: $0) } ?? fresh
    }

    /// The best roughly square icon among the page's `<link>` tags, its web manifest and /favicon.ico.
    static func bestIcon(for url: URL) async -> PlatformImage? {
        let (page, leftSite) = await pageDocument(url)
        // A page that sends the request to another site (Behance to Adobe's sign-in) has no icon of its own to give: the other
        // site's icons were being stored under this one's name.
        if leftSite { return nil }
        var candidates: [(source: URL, edge: Double, touch: Bool)] = []
        var manifest: URL?
        for link in (try? page?.select("link[rel][href]").array()) ?? [] {
            guard let rel = try? link.attr("rel").lowercased(), let href = try? link.absUrl("href"),
                  let source = URL(string: href) else { continue }
            if rel == "manifest" { manifest = source }
            guard ["icon", "shortcut icon", "apple-touch-icon", "apple-touch-icon-precomposed"].contains(rel) else { continue }
            candidates.append((source, largestEdge((try? link.attr("sizes")) ?? ""), rel.hasPrefix("apple")))
        }
        if let manifest { candidates += await manifestIcons(manifest).map { ($0.source, $0.edge, false) } }
        if let ico = URL(string: "/favicon.ico", relativeTo: url)?.absoluteURL { candidates.append((ico, 0, false)) }
        // Declared size first; icons with no size attribute come last but still get a chance.
        // SVG last: drawn at the stored size, it is only used when a site offers nothing else (The Toolbox).
        func isSVG(_ url: URL) -> Bool { url.path.lowercased().hasSuffix(".svg") }
        var seen = Set<URL>()
        let unique = candidates.filter { seen.insert($0.source).inserted }
        let ordered = Array(unique.filter { !isSVG($0.source) }.sorted { $0.edge > $1.edge }.prefix(4)) + unique.filter { isSVG($0.source) }.prefix(1)
        var best: (image: PlatformImage, rank: IconRank)?
        for candidate in ordered {
            guard let image = await PageSession.downloadImage(from: candidate.source) else { continue }
            if isSVG(candidate.source) {
                // A vector has no pixel size of its own: ask for it at the stored size.
                image.size = NSSize(width: maxStoredEdge, height: maxStoredEdge)
                if best != nil { continue }
            }
            let rank = IconRank(image, touchIcon: candidate.touch)
            if rank.usable, !image.isBlank, best == nil || rank > best!.rank { best = (image, rank) }
        }
        return best.map { $0.image.trimmedToContent().downscaled(toEdge: maxStoredEdge) }
    }

    /// "32x32 64x64" is 64; no size is 0.
    private static func largestEdge(_ sizes: String) -> Double {
        sizes.lowercased().split(separator: " ").compactMap { Double($0.prefix { $0 != "x" }) }.max() ?? 0
    }

    private static func manifestIcons(_ url: URL) async -> [(source: URL, edge: Double)] {
        struct Manifest: Decodable {
            struct Icon: Decodable { let src: String; let sizes: String? }
            let icons: [Icon]?
        }
        guard let (data, _) = await fetch(url), let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return [] }
        return (manifest.icons ?? []).compactMap { icon in
            URL(string: icon.src, relativeTo: url).map { ($0.absoluteURL, largestEdge(icon.sizes ?? "")) }
        }
    }

    /// Fetched as Safari: sites like Cosmos and Behance refuse the app's own name with 403. A site that turns automated
    /// visitors away often still sends its page head with the icon links, so a refusal's body counts too.
    private static func fetch(_ url: URL) async -> (Data, HTTPURLResponse)? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        if let agent = PlatformUserAgent.custom { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
        guard let (data, response) = try? await URLSession.cookieless.data(for: request),
              let response = response as? HTTPURLResponse, (200..<500).contains(response.statusCode) else { return nil }
        return (data, response)
    }

    /// The page's HTML, asked for without its query: icons do not depend on it, and a one-time link (a sign-in, an
    /// unsubscribe) must not be opened a second time behind the user's back. Nil when it can't be read.
    /// `leftSite` is true when the request ended on a different host than it asked for.
    private static func pageDocument(_ url: URL) async -> (document: Document?, leftSite: Bool) {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.query = nil
        parts?.fragment = nil
        guard let (data, response) = await fetch(parts?.url ?? url),
              (response.mimeType ?? "text/html").contains("html"),
              let html = String(data: data.prefix(2_000_000), encoding: .utf8) ?? String(data: data.prefix(2_000_000), encoding: .isoLatin1) else { return (nil, false) }
        if let final = response.url?.host()?.lowercased(), let asked = url.host()?.lowercased(),
           final != asked, !final.hasSuffix("." + asked), !asked.hasSuffix("." + final) { return (nil, true) }
        return (try? SwiftSoup.parse(html, response.url?.absoluteString ?? url.absoluteString), false)
    }
}

private actor FaviconFetches {
    static let shared = FaviconFetches()
    private var inFlight = Set<String>()
    private var failedUntil: [String: Date] = [:]
    /// False when another call is already fetching `key`, or a fetch for it failed in the last day.
    func begin(_ key: String) -> Bool {
        if let until = failedUntil[key], until > Date() { return false }
        return inFlight.insert(key).inserted
    }
    func end(_ key: String) { inFlight.remove(key) }
    func markFailed(_ key: String) { failedUntil[key] = Date().addingTimeInterval(24 * 60 * 60) }
}

#endif
