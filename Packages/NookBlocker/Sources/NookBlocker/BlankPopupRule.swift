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

    /// Whether the window went where the person clicked: one of `visited` is on the link's host, or the link carries
    /// its address, as a mail app's redirect does. Mail apps open a clicked link through a blank window.
    public static func isClickedLink(_ link: URL, _ visited: [URL]) -> Bool {
        func web(_ url: URL) -> String? {
            guard ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host?.lowercased() else { return nil }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        guard web(link) != nil else { return false }
        let carried = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?
            .compactMap { $0.value.flatMap(URL.init(string:)).flatMap(web) } ?? []
        let named = Set(carried + [web(link)].compactMap { $0 })
        return visited.contains { web($0).map(named.contains) ?? false }
    }

    /// Whether the window may show `url`, answered with `mimeType`. `sameSite` says it is the opener's own site.
    /// Downloads are not asked: nothing is shown.
    public static func mayShow(_ url: URL, mimeType: String?, openedBy opener: URL, sameSite: Bool) -> Bool {
        switch url.scheme?.lowercased() {
        case "http", "https":
            return sameSite || mimeType?.lowercased() == "application/pdf" || isTrustedFlow(url)
                || TrustedSites.isMeeting(url) || TrustedSites.isMailOrWork(opener)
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
