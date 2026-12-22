// Licensed under GPL-3.0. See LICENSE.
//
//  ChromiumCookies.swift
//  Nook
//
//  One profile's cookies, shared by WebKit and Chromium. It keeps what both last agreed on, so only what changed goes
//  over, and a cookie one of them deleted goes in the other. Without it an old Chromium tab gave WebKit back the
//  sign-in that was just cleared, or half of one, which Google answers with "a problem with your cookie settings".
//  Which cookies both had, not what they hold, is kept on disk: one signed out of while Chromium was not running then goes
//  in Chromium too as it starts.
//

import Foundation

struct ChromiumCookies {
    struct Key: Hashable {
        let name, domain, path: String
        init(_ c: HTTPCookie) { self.init(name: c.name, domain: c.domain.lowercased(), path: c.path) }
        init(name: String, domain: String, path: String) { (self.name, self.domain, self.path) = (name, domain, path) }
    }
    /// `inWebKit`, `inChromium`: seen there with this value. One never seen there was refused, not deleted.
    private struct Known { var value: String, inWebKit = false, inChromium = false }
    private var known: [Key: Known] = [:]
    /// Deleted in one (`inWebKit` says which) with this value, until the other has it gone too. The other's report of it
    /// before then is late, not a new cookie: two syncs cross as a page loads.
    private var deleted: [Key: (value: String, inWebKit: Bool)] = [:]

    init() {}
    /// From `saved` of an earlier run. The value is not known: "" matches whatever Chromium has.
    init(saved: [[String]]) {
        for row in saved where row.count == 3 { known[Key(name: row[0], domain: row[1], path: row[2])] = Known(value: "", inWebKit: true, inChromium: true) }
    }
    var saved: [[String]] { known.filter { $1.inWebKit && $1.inChromium }.keys.map { [$0.name, $0.domain, $0.path] } }

    /// A page opens in Chromium with `webKit`, every cookie there: the ones to set, and the ones WebKit no longer has.
    mutating func toChromium(_ webKit: [HTTPCookie]) -> (set: [HTTPCookie], drop: [Key: String]) {
        var set: [HTTPCookie] = [], here: Set<Key> = []
        for cookie in webKit {
            let key = Key(cookie)
            if late(key, cookie.value, from: true) { continue }
            here.insert(key)
            // Unchanged here since both had it: what Chromium has now is the same or newer.
            if let old = known[key], old.value == cookie.value, old.inChromium { known[key]?.inWebKit = true; continue }
            set.append(cookie)
            known[key] = Known(value: cookie.value, inWebKit: true)
        }
        let reported = Set(webKit.map(Key.init))
        deleted = deleted.filter { $1.inWebKit || reported.contains($0) }  // Gone from WebKit now, as from Chromium.
        return (set, take(inWebKit: true) { $1.inWebKit && !here.contains($0) })
    }

    /// Chromium loaded a page: `chromium` is every cookie it has for the page's site, whose domains `ours` tells.
    mutating func toWebKit(_ chromium: [HTTPCookie], ours: (String) -> Bool) -> (set: [HTTPCookie], drop: [Key: String]) {
        var set: [HTTPCookie] = [], here: Set<Key> = []
        for cookie in chromium {
            let key = Key(cookie)
            if late(key, cookie.value, from: false) { continue }
            here.insert(key)
            if known[key]?.value == cookie.value { known[key]?.inChromium = true; continue }
            set.append(cookie)
            known[key] = Known(value: cookie.value, inChromium: true)
        }
        let reported = Set(chromium.map(Key.init))
        deleted = deleted.filter { !$1.inWebKit || reported.contains($0) || !ours($0.domain) }
        return (set, take(inWebKit: false) { $1.inChromium && !here.contains($0) && ours($0.domain) })
    }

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
        for cookie in webKit where known[Key(cookie)]?.value == cookie.value { known[Key(cookie)]?.inWebKit = true }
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
