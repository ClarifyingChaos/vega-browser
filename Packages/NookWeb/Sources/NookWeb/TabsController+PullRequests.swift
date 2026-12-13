// Licensed under GPL-3.0. See LICENSE.
//
//  TabsController+PullRequests.swift
//  Nook
//

import Foundation
import NookTabsCore

extension TabsController {
    /// The open pull requests of a space's github.com login, for a favorite's hover card. Empty
    /// when signed out or when the list could not be read.
    public func pullRequests(inSpace spaceID: UUID) async -> [LivePage] {
        guard let profile = profile(forSpace: spaceID) else { return [] }
        let cookies = await profile.dataStore.httpCookieStore.allCookies()
        return (try? await GitHubPulls.fetch(cookies: cookies)) ?? []
    }

    /// A favorite's card: Gmail's unread mail, read with this space's Google sign-in, or the newest posts of the feed
    /// the site itself publishes, read without any cookies. Nil when there is nothing to read.
    public func feed(for url: URL, inSpace spaceID: UUID) async -> Feed? {
        if SiteFeed.isGmail(url) {
            guard let profile = profile(forSpace: spaceID) else { return nil }
            let cookies = await profile.dataStore.httpCookieStore.allCookies()
            guard let (data, status) = try? await LiveFetch.get(SiteFeed.gmailFeed(for: url), cookies: cookies,
                                                                 domains: ["mail.google.com", ".mail.google.com", ".google.com"]),
                  status == 200 else { return nil }
            return SiteFeed.parse(data)
        }
        guard url.scheme == "https", let (page, at) = await LiveFetch.public(url),
              let feedURL = SiteFeed.feedURL(inPage: String(decoding: page, as: UTF8.self), base: at),
              let (data, _) = await LiveFetch.public(feedURL) else { return nil }
        return SiteFeed.parse(data)
    }
}
