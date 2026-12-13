// Licensed under GPL-3.0. See LICENSE.
//
//  SiteFeed.swift
//  Nook
//
//  What a favorite's card lists: Gmail's unread mail from its own inbox feed, or a site's newest posts from the
//  RSS or Atom feed it publishes. Read only when the pointer rests on the favorite.
//

import Foundation

public struct FeedEntry: Hashable, Sendable {
    public let url: URL
    public let title: String
    public let author: String?
    public let summary: String?
    public let date: Date?
}

public struct Feed: Hashable, Sendable {
    public var entries: [FeedEntry] = []
    /// Gmail's count of unread mail, which can be more than the feed lists.
    public var unread: Int?
}

public enum SiteFeed {
    /// The account the favorite opens (mail/u/1 is the second one signed in).
    static func gmailAccount(_ url: URL) -> Int {
        let parts = url.pathComponents
        return parts.firstIndex(of: "u").flatMap { $0 + 1 < parts.count ? Int(parts[$0 + 1]) : nil } ?? 0
    }
    static func gmailFeed(for url: URL) -> URL { URL(string: "https://mail.google.com/mail/u/\(gmailAccount(url))/feed/atom")! }
    public static func gmailCompose(for url: URL) -> URL { URL(string: "https://mail.google.com/mail/u/\(gmailAccount(url))/#inbox?compose=new")! }
    /// A feed bigger than this is not a feed a card needs.
    static let maxBytes = 2_000_000

    public static func isGmail(_ url: URL?) -> Bool {
        ["mail.google.com", "gmail.com", "www.gmail.com"].contains(url?.host?.lowercased() ?? "")
    }

    // MARK: - Finding a site's feed

    /// The feed a page names in `<link rel="alternate" type="application/rss+xml" href="…">`. Only one on the page's own
    /// site, so hovering a favorite never tells a third party (a feed host) what the person keeps.
    static func feedURL(inPage html: String, base: URL) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: "<link\\b[^>]*>", options: .caseInsensitive) else { return nil }
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            guard let tagRange = Range(match.range, in: html) else { continue }
            let tag = String(html[tagRange])
            guard let rel = attribute("rel", in: tag), rel.lowercased().split(separator: " ").contains("alternate"),
                  let type = attribute("type", in: tag)?.lowercased(),
                  type == "application/rss+xml" || type == "application/atom+xml",
                  let href = attribute("href", in: tag),
                  let url = URL(string: href, relativeTo: base)?.absoluteURL,
                  url.scheme == "https", sameSite(url, base) else { continue }
            return url
        }
        return nil
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\\b\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
        for group in 1...2 {
            if let range = Range(match.range(at: group), in: tag) {
                return String(tag[range]).replacingOccurrences(of: "&amp;", with: "&")
            }
        }
        return nil
    }

    /// The same site: one host is the other's, or both end in the same last two labels (blog.example.com, example.com).
    /// shortcut: two labels treats every *.co.uk as one site; use a public suffix list if feeds start leaking across them.
    static func sameSite(_ a: URL, _ b: URL) -> Bool {
        guard let x = a.host?.lowercased(), let y = b.host?.lowercased() else { return false }
        let site = { (host: String) in host.split(separator: ".").suffix(2).joined(separator: ".") }
        return x == y || site(x) == site(y)
    }

    // MARK: - Reading a feed

    /// Atom (Gmail, YouTube) or RSS entries, in the feed's order. Nil when it is not a feed.
    static func parse(_ data: Data) -> Feed? {
        guard data.count <= maxBytes else { return nil }
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), reader.isFeed else { return nil }
        return Feed(entries: reader.entries, unread: reader.unread)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var entries: [FeedEntry] = []
        var unread: Int?
        var isFeed = false
        private var fields: [String: String]?
        private var link: String?
        private var text = ""
        private var path: [String] = []

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            let name = name.lowercased()
            path.append(name)
            text = ""
            switch name {
            case "feed", "rss", "rdf:rdf": isFeed = true
            case "entry", "item": fields = [:]; link = nil
            case "link" where fields != nil:
                // Atom: the alternate (or only) link is the page.
                if let href = attributes["href"], (attributes["rel"] ?? "alternate") == "alternate" { link = link ?? href }
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let name = name.lowercased()
            defer { path.removeLast() }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if name == "fullcount", fields == nil { unread = Int(value) }
            guard var current = fields else { return }
            switch name {
            case "entry", "item":
                if let url = URL(string: link ?? current["link"] ?? ""), ["http", "https"].contains(url.scheme ?? ""),
                   let title = current["title"], !title.isEmpty {
                    entries.append(FeedEntry(url: url, title: title,
                                             author: current["name"] ?? current["author"] ?? current["dc:creator"],
                                             summary: (current["summary"] ?? current["description"]).map(Self.plain),
                                             date: Self.date(current["updated"] ?? current["modified"] ?? current["issued"] ?? current["published"] ?? current["pubdate"])))
                }
                fields = nil
            case "title", "link", "summary", "description", "name", "author", "dc:creator", "updated", "modified", "issued", "published", "pubdate":
                // A field directly on the entry, or an author's name; first one wins.
                if current[name] == nil, !value.isEmpty { current[name] = value; fields = current }
            default: break
            }
            text = ""
        }

        /// A description can carry HTML: keep its words.
        private static func plain(_ text: String) -> String {
            text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }

        private static func date(_ text: String?) -> Date? {
            guard let text else { return nil }
            if let date = try? Date(text, strategy: .iso8601) { return date }
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: text) { return date }
            let rss = DateFormatter()
            rss.locale = Locale(identifier: "en_US_POSIX")
            for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z"] {
                rss.dateFormat = format
                if let date = rss.date(from: text) { return date }
            }
            return nil
        }
    }
}
