// Licensed under GPL-3.0. See LICENSE.
// swiftc Packages/NookBlocker/Sources/NookBlocker/OAuthDetector.swift Packages/NookBlocker/Sources/NookBlocker/BlankPopupRule.swift scripts/tests/BlankPopupCheck.swift -o /tmp/blankpopup && /tmp/blankpopup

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
        print("BlankPopupCheck passed")
    }
}
