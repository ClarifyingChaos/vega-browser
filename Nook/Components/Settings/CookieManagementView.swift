// Licensed under GPL-3.0. See LICENSE.
//
//  CookieManagementView.swift
//  Nook
//
//  Created by Jonathan Caudill on 15/08/2025.
//

import SwiftUI
import NookUI

struct CookieManagementView: View {
    @ObservedObject var cookieManager: CookieManager
    @State private var query = ""
    @State private var filter = CookieFilter.all
    @State private var sort = CookieSortOption.domain
    @State private var ascending = true
    @State private var bySite = true
    @State private var opened: String?
    @State private var detailed: CookieInfo?

    private func cookies(_ all: [CookieInfo]) -> [CookieInfo] {
        cookieManager.sortCookies(all.filter { filter.matches($0) }, by: sort, ascending: ascending)
    }

    /// Sites with a cookie the filter lets through. Found by the site's name, or by a cookie's.
    private var groups: [DomainCookieGroup] {
        let found = cookieManager.domainGroups.filter { group in
            (query.isEmpty || group.displayDomain.localizedCaseInsensitiveContains(query)
                || group.cookies.contains { $0.name.localizedCaseInsensitiveContains(query) })
                && group.cookies.contains { filter.matches($0) }
        }
        // The groups come by name already.
        let sorted = sort == .size ? found.sorted { $0.totalSize < $1.totalSize } : found
        return ascending ? sorted : sorted.reversed()
    }

    private var loose: [CookieInfo] {
        cookies(cookieManager.cookies.filter {
            query.isEmpty || $0.displayDomain.localizedCaseInsensitiveContains(query) || $0.name.localizedCaseInsensitiveContains(query)
        })
    }

    var body: some View {
        let total = cookieManager.cookies.count, sites = cookieManager.domainGroups.count
        let groups = bySite ? groups : [], loose = bySite ? [] : loose
        SiteDataPage(title: "Cookies",
                     summary: "\(total == 1 ? "1 cookie" : "\(total.formatted()) cookies") \u{00B7} \(sites == 1 ? "1 site" : "\(sites.formatted()) sites")",
                     isLoading: cookieManager.isLoading, isEmpty: groups.isEmpty && loose.isEmpty, query: $query) {
            Button("Clear Expired") { Task { await cookieManager.deleteExpiredCookies() } }
            VegaMenuDivider()
            Button("Clear All", role: .destructive) { Task { await cookieManager.deleteAllCookies() } }
        } tools: {
            VegaMenu(filter == .all ? "All" : filter.rawValue) {
                ForEach(CookieFilter.allCases, id: \.self) { Toggle($0.rawValue, isOn: picked($filter, $0)) }
            }
            VegaMenu("Sort") {
                Toggle("By site", isOn: picked($bySite, true))
                Toggle("All in one list", isOn: picked($bySite, false))
                VegaMenuDivider()
                ForEach(CookieSortOption.allCases, id: \.self) { Toggle($0.displayName, isOn: picked($sort, $0)) }
                VegaMenuDivider()
                Toggle("Ascending", isOn: picked($ascending, true))
                Toggle("Descending", isOn: picked($ascending, false))
            }
        } rows: {
            ForEach(groups, id: \.domain) { group in
                let isOpen = opened == group.domain
                SiteDataRow(site: group.displayDomain, isOpen: isOpen, name: group.displayDomain,
                            tag: group.hasExpiredCookies ? "Expired" : nil,
                            detail: group.cookieCount == 1 ? "1 cookie" : "\(group.cookieCount) cookies", size: group.totalSizeDescription,
                            open: { opened = isOpen ? nil : group.domain },
                            clear: { Task { await cookieManager.deleteCookiesForDomain(group.domain) } })
                if isOpen { ForEach(cookies(group.cookies)) { row($0, site: nil) } }
            }
            ForEach(loose) { row($0, site: $0.displayDomain) }
        }
        .task { await cookieManager.loadCookies() }
        .vegaSheet(item: $detailed) { CookieDetailsView(cookie: $0, cookieManager: cookieManager) }
    }

    private func row(_ cookie: CookieInfo, site: String?) -> some View {
        SiteDataRow(site: site, name: cookie.name, tag: cookie.isExpired ? "Expired" : nil,
                    detail: site ?? cookie.expirationStatus, size: cookie.sizeDescription,
                    open: { detailed = cookie }, clear: { Task { await cookieManager.deleteCookie(cookie) } })
    }
}
