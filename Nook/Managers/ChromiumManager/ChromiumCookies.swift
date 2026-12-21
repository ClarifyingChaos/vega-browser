// Licensed under GPL-3.0. See LICENSE.
//
//  ChromiumCookies.swift
//  Nook
//
//  One profile's cookies, shared by WebKit and Chromium. It keeps what both last agreed on, so only what changed goes
//  over, and a cookie one of them deleted goes in the other. Without it an old Chromium tab gave WebKit back the
//  sign-in that was just cleared, or half of one, which Google answers with "a problem with your cookie settings".
//  shortcut: kept in memory; a cookie WebKit loses while Chromium is not running comes back, save it if that shows.
//

import Foundation

struct ChromiumCookies {
    struct Key: Hashable {
        let name, domain, path: String
        init(_ c: HTTPCookie) { (name, domain, path) = (c.name, c.domain.lowercased(), c.path) }
    }
    /// `inWebKit`, `inChromium`: seen there with this value. One never seen there was refused, not deleted.
    private struct Known { var value: String, inWebKit = false, inChromium = false }
    private var known: [Key: Known] = [:]

    /// A page opens in Chromium with `webKit`, every cookie there: the ones to set, and the ones WebKit no longer has.
    mutating func toChromium(_ webKit: [HTTPCookie]) -> (set: [HTTPCookie], drop: [Key: String]) {
        var set: [HTTPCookie] = [], here: Set<Key> = []
        for cookie in webKit {
            let key = Key(cookie)
            here.insert(key)
            // Unchanged here since both had it: what Chromium has now is the same or newer.
            if let old = known[key], old.value == cookie.value, old.inChromium { known[key]?.inWebKit = true; continue }
            set.append(cookie)
            known[key] = Known(value: cookie.value, inWebKit: true)
        }
        return (set, take { $1.inWebKit && !here.contains($0) })
    }

    /// Chromium loaded a page: `chromium` is every cookie it has for the page's site, whose domains `ours` tells.
    mutating func toWebKit(_ chromium: [HTTPCookie], ours: (String) -> Bool) -> (set: [HTTPCookie], drop: [Key: String]) {
        var set: [HTTPCookie] = [], here: Set<Key> = []
        for cookie in chromium {
            let key = Key(cookie)
            here.insert(key)
            if known[key]?.value == cookie.value { known[key]?.inChromium = true; continue }
            set.append(cookie)
            known[key] = Known(value: cookie.value, inChromium: true)
        }
        return (set, take { $1.inChromium && !here.contains($0) && ours($0.domain) })
    }

    /// What WebKit has after taking Chromium's.
    mutating func confirm(_ webKit: [HTTPCookie]) {
        for cookie in webKit where known[Key(cookie)]?.value == cookie.value { known[Key(cookie)]?.inWebKit = true }
    }

    /// Both forgot these sites (nil: every site).
    mutating func forget(_ sites: [String]?) {
        guard let sites else { known = [:]; return }
        known = known.filter { key, _ in
            let host = key.domain.drop { $0 == "." }
            return !sites.contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }

    private mutating func take(_ gone: (Key, Known) -> Bool) -> [Key: String] {
        let dropped = known.filter { gone($0.key, $0.value) }
        for key in dropped.keys { known[key] = nil }
        return dropped.mapValues(\.value)
    }
}
