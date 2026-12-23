// Licensed under GPL-3.0. See LICENSE.
//
//  ChromiumCookies.swift
//  Nook
//
//  One profile's cookies, shared by WebKit and Chromium. It keeps what both last agreed on, so only what changed goes
//  over, and a cookie one of them deleted goes in the other. Without it an old Chromium tab gave WebKit back the
//  sign-in that was just cleared, or half of one, which Google answers with "a problem with your cookie settings".
//  Which cookies both had is kept on disk, with a fingerprint of what they held: one signed out of while Chromium was not
//  running then goes in Chromium too as it starts, and one WebKit has not changed does not replace a newer one there.
//

import CryptoKit
import Foundation

struct ChromiumCookies {
    struct Key: Hashable {
        let name, domain, path: String
        init(_ c: HTTPCookie) { self.init(name: c.name, domain: c.domain.lowercased(), path: c.path) }
        init(name: String, domain: String, path: String) { (self.name, self.domain, self.path) = (name, domain, path) }
    }
    /// `inWebKit`, `inChromium`: until when it is kept there with this value (`.distantFuture`: a session's, or not known). Nil,
    /// never seen there: refused, not deleted.
    private struct Known { var value: String, inWebKit: Date? = nil, inChromium: Date? = nil
        /// Of an earlier run's value, while `value` is not known ("").
        var mark = ""
        /// Chromium had it when its helper last ran; its next report tells whether it kept it.
        var assumed = false
    }
    private var known: [Key: Known] = [:]
    /// Deleted in one (`inWebKit` says which) with this value, until the other has it gone too. The other's report of it
    /// before then is late, not a new cookie: two syncs cross as a page loads.
    private var deleted: [Key: (value: String, inWebKit: Bool)] = [:]
    /// Kept by Chromium for one site alone (partitioned). Given the ordinary cookie too, the site would get both.
    private var apart: Set<Key> = []

    init() {}
    /// From `saved` of an earlier run. The value is not known: "" matches whatever Chromium has.
    init(saved: [[String]]) {
        for row in saved where row.count >= 3 {
            let end = row.count > 3 ? Double(row[3]).map(Date.init(timeIntervalSince1970:)) ?? .distantFuture : .distantFuture
            known[Key(name: row[0], domain: row[1], path: row[2])] = Known(value: "", inWebKit: end, inChromium: end, mark: row.count > 4 ? row[4] : "")
        }
    }
    /// Name, domain, path, until when ("" when it has no end) and the value's fingerprint.
    var saved: [[String]] {
        known.compactMap { key, was in
            guard let end = was.inWebKit, let other = was.inChromium ?? (was.assumed ? end : nil) else { return nil }
            let until = min(end, other)
            return [key.name, key.domain, key.path, until == .distantFuture ? "" : String(Int(until.timeIntervalSince1970)),
                    was.value.isEmpty ? was.mark : Self.mark(was.value)]
        }
    }
    private static func mark(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Vega Chromium 1 kept each host's own cookie a second time, for its subdomains too (".accounts.google.com"). A site gets
    /// both, one of them stale, and Google answers with its cookie error. These are the second ones of `webKit`'s, in `site`.
    static func doubles(of webKit: [HTTPCookie], in site: String = "") -> Set<Key> {
        Set(webKit.lazy.filter { !$0.domain.hasPrefix(".") && $0.domain.lowercased().hasSuffix(site) }
            .map { Key(name: $0.name, domain: "." + $0.domain.lowercased(), path: $0.path) })
    }
    /// The site a cookie is kept for alone (CHIPS), nil for an ordinary one. Each engine keeps its own: they are never shared.
    static func partition(_ cookie: HTTPCookie) -> String? { cookie.properties?[HTTPCookiePropertyKey("StoragePartition")] as? String }
    /// Whether that site is the cookie's own, where it takes the ordinary one's place.
    static func own(_ domain: String, partition: String) -> Bool {
        guard let site = URL(string: partition)?.host()?.lowercased() else { return false }
        return ("." + domain.drop { $0 == "." }.lowercased()).hasSuffix("." + site)
    }
    mutating func keepApart(_ keys: Set<Key>) {
        apart.formUnion(keys)
        for key in keys { known[key] = nil }
    }

    /// Gone from WebKit, whatever their value, and to go from Chromium.
    mutating func drop(_ keys: Set<Key>) {
        for key in keys { known[key] = nil; deleted[key] = ("", true) }
    }

    /// A page opens in Chromium with `webKit`, every cookie there: the ones to set, and the ones WebKit no longer has.
    mutating func toChromium(_ webKit: [HTTPCookie]) -> (set: [HTTPCookie], drop: [Key: String]) {
        var set: [HTTPCookie] = [], here: Set<Key> = []
        for cookie in webKit where !apart.contains(Key(cookie)) {
            let key = Key(cookie), end = Self.end(cookie)
            if late(key, cookie.value, from: true) { continue }
            here.insert(key)
            if known[key].map({ $0.value.isEmpty && !$0.mark.isEmpty && $0.mark == Self.mark(cookie.value) }) == true {
                known[key] = Known(value: cookie.value, assumed: true)
            }
            if let old = known[key], old.value == cookie.value, old.assumed { known[key]?.inWebKit = end; continue }
            // Unchanged here since both had it: what Chromium has now is the same or newer.
            if let old = known[key], old.value == cookie.value, let there = old.inChromium {
                known[key]?.inWebKit = end
                if !Self.renewed(end, there) { continue }
                known[key]?.inChromium = end
            } else { known[key] = Known(value: cookie.value, inWebKit: end) }
            set.append(cookie)
        }
        let reported = Set(webKit.map(Key.init))
        deleted = deleted.filter { $1.inWebKit || reported.contains($0) }  // Gone from WebKit now, as from Chromium.
        return (set, take(inWebKit: true) { $1.inWebKit.map(Self.lasts) == true && !here.contains($0) })
    }

    /// Chromium loaded a page: `chromium` is every cookie it has for the page's site, whose domains `ours` tells.
    mutating func toWebKit(_ chromium: [HTTPCookie], ours: (String) -> Bool) -> (set: [HTTPCookie], drop: [Key: String]) {
        var set: [HTTPCookie] = [], here: Set<Key> = []
        for cookie in chromium where !apart.contains(Key(cookie)) {
            let key = Key(cookie), end = Self.end(cookie)
            if late(key, cookie.value, from: false) { continue }
            here.insert(key)
            if let old = known[key], old.value == cookie.value {
                known[key]?.inChromium = end
                known[key]?.assumed = false
                guard let there = old.inWebKit, Self.renewed(end, there) else { continue }
                known[key]?.inWebKit = end
            } else { known[key] = Known(value: cookie.value, inChromium: end) }
            set.append(cookie)
        }
        // Not kept after all: sent again.
        known = known.filter { !$1.assumed || here.contains($0) || !ours($0.domain) }
        let reported = Set(chromium.map(Key.init))
        deleted = deleted.filter { !$1.inWebKit || reported.contains($0) || !ours($0.domain) }
        return (set, take(inWebKit: false) { $1.inChromium.map(Self.lasts) == true && !here.contains($0) && ours($0.domain) })
    }

    /// No engine keeps one over 400 days: WebKit's longer ones would else look renewed at every look.
    private static func end(_ cookie: HTTPCookie) -> Date { cookie.expiresDate.map { min($0, .now + 390 * 86_400) } ?? .distantFuture }
    /// The same value kept longer (a visit renews many sign-ins this way). An hour's slack, as the engines round.
    private static func renewed(_ end: Date, _ there: Date) -> Bool { end != .distantFuture && (there == .distantFuture || end > there + 3600) }
    /// One that ran out was not deleted, so the other's, renewed since, stays.
    private static func lasts(_ end: Date) -> Bool { end > .now }

    /// A report, from WebKit or not, of what the other deleted, with the value it had ("" after a restart: any). Another
    /// value, or the cookie back where it was deleted, is a new cookie, and the deletion is over.
    private mutating func late(_ key: Key, _ value: String, from webKit: Bool) -> Bool {
        guard let gone = deleted[key] else { return false }
        if gone.inWebKit != webKit, gone.value.isEmpty || gone.value == value { return true }
        deleted[key] = nil
        return false
    }

    /// What WebKit has after taking Chromium's.
    mutating func confirm(_ webKit: [HTTPCookie]) {
        for cookie in webKit where known[Key(cookie)]?.value == cookie.value { known[Key(cookie)]?.inWebKit = Self.end(cookie) }
    }

    /// Both forgot these sites (nil: every site).
    mutating func forget(_ sites: [String]?) {
        guard let sites else { known = [:]; deleted = [:]; return }
        let kept = { (key: Key) in
            let host = key.domain.drop { $0 == "." }
            return !sites.contains { host == $0 || host.hasSuffix("." + $0) }
        }
        known = known.filter { kept($0.key) }
        deleted = deleted.filter { kept($0.key) }
    }

    /// Deleted in WebKit (`inWebKit`) or Chromium: dropped in the other.
    private mutating func take(inWebKit: Bool, _ gone: (Key, Known) -> Bool) -> [Key: String] {
        let dropped = known.filter { gone($0.key, $0.value) }
        for (key, was) in dropped { known[key] = nil; deleted[key] = (was.value, inWebKit) }
        return dropped.mapValues(\.value)
    }
}
