// Licensed under GPL-3.0. See LICENSE.
//
//  ChromiumCookiesCheck.swift
//
//  Cookies shared by WebKit and Chromium: only changes go over, and deletions too.
//
//    swiftc Nook/Managers/ChromiumManager/ChromiumCookies.swift scripts/tests/ChromiumCookiesCheck.swift \
//           -o /tmp/chromium-cookies-check && /tmp/chromium-cookies-check
//

import Foundation

func cookie(_ name: String, _ value: String, _ domain: String) -> HTTPCookie {
    HTTPCookie(properties: [.name: name, .value: value, .domain: domain, .path: "/"])!
}

@main
struct ChromiumCookiesCheck {
    static func main() {
        let google = { (domain: String) in domain.hasSuffix("google.com") }
        let sid = cookie("SID", "1", ".google.com"), lsid = cookie("LSID", "1", "accounts.google.com")
        let other = cookie("a", "1", "example.com")

        // A sign-in made in Chromium goes to WebKit once, whole.
        var c = ChromiumCookies()
        precondition(c.toWebKit([sid, lsid], ours: google).set.count == 2)
        c.confirm([sid, lsid, other])
        precondition(c.toWebKit([sid, lsid], ours: google).set.isEmpty)
        // Cleared in WebKit: an old tab's load does not bring it back, and the next page drops it in Chromium.
        precondition(c.toWebKit([sid, lsid], ours: google).set.isEmpty)
        let cleared = c.toChromium([other])
        precondition(cleared.set.map(\.name) == ["a"] && cleared.drop.count == 2 && cleared.drop[.init(lsid)] == "1")

        // Signed in again in WebKit: the new one goes over, and Chromium's old one never comes back.
        c = ChromiumCookies()
        _ = c.toWebKit([sid], ours: google); c.confirm([sid])
        let newer = cookie("SID", "2", ".google.com")
        precondition(c.toChromium([newer]).set.map(\.value) == ["2"])
        precondition(c.toWebKit([newer], ours: google).set.isEmpty)
        // Chromium's own change since is not overwritten by WebKit's older one.
        precondition(c.toChromium([newer]).set.isEmpty)

        // Signed out in Chromium: gone in WebKit too. Another site's cookies are not this page's to drop.
        c = ChromiumCookies()
        _ = c.toChromium([sid, lsid, other])
        _ = c.toWebKit([sid, lsid], ours: google); _ = c.toWebKit([other], ours: { $0 == "example.com" })
        precondition(c.toWebKit([], ours: google).drop.count == 2)

        // Refused by Chromium, or by WebKit: never taken for deleted.
        c = ChromiumCookies()
        _ = c.toChromium([sid])
        precondition(c.toWebKit([], ours: google).drop.isEmpty)
        _ = c.toWebKit([lsid], ours: google)
        precondition(c.toChromium([sid]).drop.isEmpty)

        // A site forgotten in both starts afresh; a look-alike does not match.
        c = ChromiumCookies()
        _ = c.toChromium([sid, other]); _ = c.toWebKit([sid], ours: google)
        c.forget(["google.com"]); precondition(c.toChromium([sid]).set.count == 1)
        _ = c.toWebKit([sid], ours: google); c.forget(["oogle.com"]); precondition(c.toChromium([sid]).set.isEmpty)
        print("ChromiumCookiesCheck passed")
    }
}
