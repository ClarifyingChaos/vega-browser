// Licensed under GPL-3.0. See LICENSE.
//
//  BlankPopupRule.swift
//  Nook
//
//  FORK: what a window a page opened blank may go on to show. Sites open one and then send it a statement or an
//  invoice; ad scripts open one and then send it an advertisement. So it opens, and where it goes is judged.
//

import Foundation

public enum BlankPopupRule {
    /// Payment pages a window is sent to by address rather than by a form.
    private static let paymentHosts = ["paypal.com", "stripe.com", "razorpay.com", "payu.in", "paytm.com", "paytm.in", "phonepe.com"]

    /// A sign-in or payment page: the window then moves on as any other.
    public static func isTrustedFlow(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return url.scheme?.lowercased() == "https"
            && (OAuthDetector.isLikelyOAuthURL(url) || paymentHosts.contains { host == $0 || host.hasSuffix("." + $0) })
    }

    /// Whether the window may show `url`, answered with `mimeType`. `sameSite` says it is the opener's own site.
    /// Downloads are not asked: nothing is shown.
    public static func mayShow(_ url: URL, mimeType: String?, openedBy opener: URL, sameSite: Bool) -> Bool {
        switch url.scheme?.lowercased() {
        case "http", "https":
            return sameSite || mimeType?.lowercased() == "application/pdf" || isTrustedFlow(url)
        case "blob":
            // The opener's own made-up file, never another origin's.
            guard let scheme = opener.scheme, let host = opener.host else { return false }
            let origin = "\(scheme)://\(host)" + (opener.port.map { ":\($0)" } ?? "")
            return url.absoluteString.lowercased().hasPrefix("blob:\(origin.lowercased())/")
        default:
            return true
        }
    }
}
