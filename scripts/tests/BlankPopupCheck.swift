// Licensed under GPL-3.0. See LICENSE.
// swiftc Packages/NookBlocker/Sources/NookBlocker/OAuthDetector.swift Packages/NookBlocker/Sources/NookBlocker/BlankPopupRule.swift Packages/NookBlocker/Sources/NookBlocker/TrustedSites.swift scripts/tests/BlankPopupCheck.swift -o /tmp/blankpopup && /tmp/blankpopup

import Foundation

@main
struct BlankPopupCheck {
    static func main() {
        let shop = URL(string: "https://shop.example.com:8443/orders")!
        func shows(_ address: String, mime: String? = "text/html", sameSite: Bool = false) -> Bool {
            BlankPopupRule.mayShow(URL(string: address)!, mimeType: mime, openedBy: shop, sameSite: sameSite)
        }
        // The ad case.
        precondition(!shows("https://ads.example.net/win"))
        precondition(!shows("http://ads.example.net/win"))
        precondition(shows("https://shop.example.com/invoice", sameSite: true))
        precondition(shows("https://files.cdn.test/statement", mime: "application/pdf"))
        // Sign-in and payment, over https only; a look-alike name is not one.
        precondition(shows("https://accounts.google.com/o/oauth2/v2/auth"))
        precondition(shows("https://api.razorpay.com/v1/checkout"))
        precondition(!shows("http://api.razorpay.com/v1/checkout"))
        precondition(!shows("https://evilpaypal.com/"))
        precondition(!shows("https://paypal.com.evil.test/"))
        // The opener's own blob, not another origin's.
        precondition(shows("blob:https://shop.example.com:8443/6f1c"))
        precondition(!shows("blob:https://shop.example.com/6f1c"))
        precondition(!shows("blob:https://ads.example.net/6f1c"))
        precondition(shows("about:blank"))
        // A link the person clicked, opened through a blank window as mail apps do.
        func clicked(_ link: String, _ visited: String...) -> Bool {
            BlankPopupRule.isClickedLink(URL(string: link)!, visited.map { URL(string: $0)! })
        }
        precondition(clicked("https://news.example.net/a", "https://news.example.net/a"))
        precondition(clicked("https://www.news.example.net/a", "https://news.example.net/b"))
        // A tracking link that redirects: the first address is the link's own.
        precondition(clicked("https://click.mailer.test/t/1", "https://click.mailer.test/t/1", "https://shop.test/"))
        precondition(clicked("https://www.google.com/url?q=https%3A%2F%2Fshop.test%2Fx", "https://shop.test/x"))
        // An ad riding on a click on some other link.
        precondition(!clicked("https://news.example.net/a", "https://ads.example.net/win"))
        precondition(!clicked("https://news.example.net/a", "https://news.example.net.evil.test/"))
        precondition(!clicked("javascript:void(0)", "https://ads.example.net/"))
        // Mail and work apps, and meetings.
        func opens(_ address: String, from opener: String) -> Bool {
            BlankPopupRule.mayShow(URL(string: address)!, mimeType: "text/html", openedBy: URL(string: opener)!, sameSite: false)
        }
        precondition(opens("https://anything.example.net/", from: "https://mail.google.com/mail/u/0"))
        precondition(!opens("https://anything.example.net/", from: "https://sites.google.com/view/x"))
        precondition(!opens("https://anything.example.net/", from: "https://mail.google.com.evil.test/"))
        precondition(!opens("https://anything.example.net/", from: "http://mail.google.com/"))
        precondition(opens("https://us02web.zoom.us/j/1", from: "https://example.com/"))
        precondition(opens("https://meet.google.com/abc", from: "https://example.com/"))
        precondition(!opens("https://evilzoom.us/j/1", from: "https://example.com/"))
        precondition(!opens("https://zoom.us.evil.test/j/1", from: "https://example.com/"))
        print("BlankPopupCheck passed")
    }
}
