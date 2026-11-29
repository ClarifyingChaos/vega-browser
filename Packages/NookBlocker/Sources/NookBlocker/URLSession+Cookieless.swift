// Licensed under GPL-3.0. See LICENSE.
//
//  URLSession+Cookieless.swift
//  Nook
//
//  FORK: what Vega's own requests to the web go through (icons, suggestions, lookups). `URLSession.shared` stores
//  and replays cookies in a jar that clearing browsing data never touches, so a site could recognize this Mac by it.
//

import Foundation

extension URLSession {
    /// No cookies, no stored credentials, nothing cached on disk.
    public static let cookieless: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config)
    }()
}
