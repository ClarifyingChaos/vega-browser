// Licensed under GPL-3.0. See LICENSE.
//
//  SitePreferences.swift
//  NookSettings
//
//  FORK: per-site settings kept by host: JavaScript, mobile site, automatic Picture-in-Picture, Chromium.
//  A missing value means "use the app's default", so a site only stores what was changed.
//

import Foundation
import Observation
import OSLog

public struct SitePrefs: Codable, Equatable, Sendable {
    /// False turns JavaScript off for the site.
    public var javaScript: Bool?
    /// True asks for the mobile version of the site, false for the desktop one.
    public var mobileSite: Bool?
    /// Overrides Settings > General > Keep videos playing in the sidebar for this site.
    public var autoPiP: Bool?
    /// True lets the site open pop-up windows, false blocks them; unset follows Settings > Privacy > Block pop-up ads (on).
    public var allowsPopups: Bool?
    /// Safari's Auto-Play choice for the site; unset allows all, as before.
    public var autoplay: SiteAutoplay?
    /// True removes the site's cookies and data once its last tab closes, and when Vega quits.
    public var forgetOnClose: Bool?
    /// False stops the site asking to open other apps (Mail, Zoom); unset asks. Links a person clicks still open them.
    public var opensApps: Bool?
    /// False hides the unread count on the site's favourite.
    public var unreadBadge: Bool?
    /// True loads the site in Chromium instead of WebKit.
    public var chromium: Bool?

    public init(javaScript: Bool? = nil, mobileSite: Bool? = nil, autoPiP: Bool? = nil, allowsPopups: Bool? = nil, autoplay: SiteAutoplay? = nil,
                forgetOnClose: Bool? = nil) {
        self.javaScript = javaScript
        self.mobileSite = mobileSite
        self.autoPiP = autoPiP
        self.allowsPopups = allowsPopups
        self.autoplay = autoplay
        self.forgetOnClose = forgetOnClose
    }

    public var isDefault: Bool {
        javaScript == nil && mobileSite == nil && autoPiP == nil && allowsPopups == nil && autoplay == nil && forgetOnClose == nil
            && opensApps == nil && unreadBadge == nil && chromium == nil
    }
}

@MainActor
@Observable
public final class SitePreferences {
    public static let shared = SitePreferences()

    public private(set) var sites: [String: SitePrefs] = [:]

    @ObservationIgnored private let url: URL
    @ObservationIgnored private let log = Logger(subsystem: "com.vega.browser", category: "SitePreferences")

    public init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.vega.browser")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("site-preferences.json")
        if let data = try? Data(contentsOf: url) {
            do { sites = try JSONDecoder().decode([String: SitePrefs].self, from: data) }
            // A file that does not decode is kept aside, never overwritten.
            catch {
                log.error("site-preferences.json unreadable: \(error.localizedDescription)")
                try? FileManager.default.moveItem(at: url, to: base.appendingPathComponent("site-preferences-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
            }
        }
    }

    /// The sites marked to be forgotten when closed.
    public var forgottenOnClose: [String] { sites.compactMap { $0.value.forgetOnClose == true ? $0.key : nil } }

    /// `www.` is dropped so a site's two spellings share one entry.
    public static func key(for host: String?) -> String? {
        guard var host = host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    public func prefs(for host: String?) -> SitePrefs {
        Self.key(for: host).flatMap { sites[$0] } ?? SitePrefs()
    }

    public func update(_ host: String?, _ change: (inout SitePrefs) -> Void) {
        guard let key = Self.key(for: host) else { return }
        var value = sites[key] ?? SitePrefs()
        change(&value)
        sites[key] = value.isDefault ? nil : value
        save()
    }

    /// Moves Auto-Play and sidebar video choices out of the permission records, where playback never read them.
    /// A choice already made here wins.
    public func adopt(_ records: inout [String: SitePermissionRecord]) {
        for (host, record) in records where record.autoplay != nil || record.autoPictureInPicture != nil {
            update(host) {
                $0.autoplay = $0.autoplay ?? record.autoplay
                $0.autoPiP = $0.autoPiP ?? record.autoPictureInPicture
            }
            records.update(host) {
                $0.autoplay = nil
                $0.autoPictureInPicture = nil
            }
        }
    }

    /// Forgets everything stored for the site.
    public func reset(_ host: String?) {
        guard let key = Self.key(for: host), sites[key] != nil else { return }
        sites[key] = nil
        save()
    }

    private func save() {
        do {
            try JSONEncoder().encode(sites).write(to: url, options: .atomic)
        } catch {
            log.error("site preferences save failed: \(error.localizedDescription)")
        }
    }
}
