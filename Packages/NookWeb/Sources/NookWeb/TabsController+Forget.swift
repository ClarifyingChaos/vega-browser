// Licensed under GPL-3.0. See LICENSE.
//
//  TabsController+Forget.swift
//  NookWeb
//
//  FORK: Forget When Closed. A marked site's cookies, storage and cache go a little after its last tab closes, and
//  when Vega quits, in every space. History, passwords, downloads and the tabs themselves stay.
//

import Foundation
import NookSettings
import NookTabsCore
import WebKit

extension TabsController {
    /// Set by the app: forgets these sites (nil: every site) in Chromium's profiles too, and waits until it has.
    @MainActor public static var forgetInChromium: (([String]?) async -> Void)?
    /// Set by the app: deletes a deleted space's profile data in Chromium.
    @MainActor public static var dropInChromium: ((UUID) async -> Void)?
    /// Set by the app: a private window closed, so its in-memory Chromium profile goes.
    @MainActor public static var dropPrivateInChromium: ((UUID) -> Void)?

    /// Long enough for Reopen Closed Tab to bring a page back still signed in.
    static let forgetDelay: Duration = .seconds(30)

    /// Called as a page ends. Each close starts the wait again.
    func scheduleForgetting() {
        guard !SitePreferences.shared.forgottenOnClose.isEmpty else { return }
        forgetTask?.cancel()
        forgetTask = Task { [weak self] in
            try? await Task.sleep(for: Self.forgetDelay)
            guard !Task.isCancelled else { return }
            await self?.forgetSites(evenOpen: false)
        }
    }

    /// Hosts with a tab: live and sleeping pages, the open pages of pinned tabs and favorites, and every tab not yet
    /// loaded since launch. A pinned tab or favorite whose page was closed has none.
    private var openHosts: [String] {
        let pages = sessions.filter { !$0.isPrivate }.map(\.url) + device.openPages.values.map(\.url)
        let tabs = tree.items.keys.compactMap { id in
            tree.item(id).flatMap { tree.scope(of: id) == .synced ? nil : $0.url }
        }
        return (pages + tabs).compactMap { $0.host() }
    }

    /// Removes the marked sites' data: all of them with `evenOpen` (quitting), else those with no tab left.
    public func forgetSites(evenOpen: Bool) async {
        let marked = SitePreferences.shared.forgottenOnClose
        guard !marked.isEmpty else { return }
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let profiles = allSpaceProfiles
        var forgotten: Set<String> = []
        for store in profiles.map(\.dataStore) + [.default()] {
            let records = await store.dataRecords(ofTypes: types)
            // Read after the wait above: a tab opened in the meantime keeps its site.
            let open = evenOpen ? [] : openHosts
            let gone = records.filter { ForgetSites.forgets(record: $0.displayName, marked: marked, openHosts: open) }
            forgotten.formUnion(gone.map(\.displayName))
            guard !gone.isEmpty else { continue }
            await store.removeData(ofTypes: types, for: gone)
            // The saved copy of session cookies follows at once, or a quit would bring them back at the next launch.
            await profiles.first { $0.dataStore === store }?.saveSessionCookiesNow()
        }
        // Chromium's copies too, and a marked site only Chromium kept (WebKit has no record of it).
        let open = evenOpen ? [] : openHosts
        forgotten.formUnion(marked.filter { site in !open.contains { $0 == site || $0.hasSuffix("." + site) } })
        if !forgotten.isEmpty { await Self.forgetInChromium?(forgotten.sorted()) }
    }
}
