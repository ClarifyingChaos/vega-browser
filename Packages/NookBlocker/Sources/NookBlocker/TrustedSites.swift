// Licensed under GPL-3.0. See LICENSE.
//
//  TrustedSites.swift
//  NookBlocker
//
//  The sites whose clicks, and the meetings whose pages, the pop-up blocker lets through. The page-side guard
//  (BrowserConfig) names the same hosts; scripts/check-popup-guard.mjs holds the two together.
//

import Foundation

public enum TrustedSites {
    /// Mail and work apps: what you click there opens. Whole names only, so a look-alike is not one.
    public static let mailAndWork = [
        "mail.google.com", "calendar.google.com", "docs.google.com", "drive.google.com", "chat.google.com", "meet.google.com",
        "outlook.live.com", "outlook.office.com", "outlook.office365.com", "teams.microsoft.com", "teams.live.com",
        "app.slack.com", "mail.zoho.com", "mail.zoho.in", "mail.proton.me", "mail.yahoo.com", "www.icloud.com",
    ]
    /// Meetings open from anywhere you click. A leading dot takes the name's subdomains too.
    public static let meetings = ["meet.google.com", ".zoom.us", ".zoom.com", "teams.microsoft.com", "teams.live.com", ".webex.com"]

    public static func isMailOrWork(_ url: URL) -> Bool { matches(url, mailAndWork) }
    public static func isMeeting(_ url: URL) -> Bool { matches(url, meetings) }

    private static func matches(_ url: URL, _ names: [String]) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return names.contains { $0.hasPrefix(".") ? host.hasSuffix($0) || host == $0.dropFirst() : host == $0 }
    }
}
