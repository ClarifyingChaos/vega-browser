// Licensed under GPL-3.0. See LICENSE.
//
//  LiveFetch.swift
//  Nook
//
//  The signed-in request behind a favorite's pull request card (GitHubPulls.swift). It sends the
//  space's own cookies for the asked domains only.
//

import Foundation
import NookTabsCore

enum LiveFetch {
    enum Failure: Error { case signedOut, failed }

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    /// A signed-out request redirects to the login page; following it would carry the cookies on.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
            nil
        }
    }

    /// GET with only the cookies set for `domains`. Signed out (no cookies) throws before any request.
    static func get(_ url: URL, cookies: [HTTPCookie], domains: Set<String>, headers: [String: String] = [:]) async throws -> (Data, Int) {
        let ours = cookies.filter { domains.contains($0.domain) }
        guard !ours.isEmpty else { throw Failure.signedOut }
        var request = URLRequest(url: url)
        request.allHTTPHeaderFields = HTTPCookie.requestHeaderFields(with: ours).merging(headers) { $1 }
        if let agent = PlatformUserAgent.custom { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
        guard let (data, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { throw Failure.failed }
        return (data, status)
    }

    /// GET with no cookies, for a site's public page or feed. One redirect is followed when it stays on the same site
    /// (example.com to www.example.com). Returns the body and where it came from.
    static func `public`(_ url: URL, redirects: Int = 1) async -> (Data, URL)? {
        var request = URLRequest(url: url)
        if let agent = PlatformUserAgent.custom { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
        guard let (bytes, response) = try? await session.bytes(for: request), let http = response as? HTTPURLResponse else { return nil }
        if (300..<400).contains(http.statusCode), redirects > 0,
           let location = http.value(forHTTPHeaderField: "Location"), let next = URL(string: location, relativeTo: url)?.absoluteURL,
           next.scheme == "https", SiteFeed.sameSite(next, url) {
            bytes.task.cancel()
            return await `public`(next, redirects: redirects - 1)
        }
        // Read only up to the limit: a site cannot make a hover download more.
        guard http.statusCode == 200, http.expectedContentLength <= SiteFeed.maxBytes else { bytes.task.cancel(); return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > SiteFeed.maxBytes { bytes.task.cancel(); return nil }
            }
        } catch { return nil }
        return (data, url)
    }

    /// What github.com's own pages send with a JSON route request.
    static let gitHubJSONHeaders = [
        "Accept": "application/json",
        "X-Requested-With": "XMLHttpRequest",
        "GitHub-Verified-Fetch": "true",
    ]
}
