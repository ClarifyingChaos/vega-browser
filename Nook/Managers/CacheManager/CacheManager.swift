// Licensed under GPL-3.0. See LICENSE.
//
//  CacheManager.swift
//  Nook
//
//  Created by Jonathan Caudill on 15/08/2025.
//

import Foundation
import WebKit
import NookWeb

@MainActor
class CacheManager: ObservableObject {
    // Active data store for cache operations. Switchable per profile.
    private var dataStore: WKWebsiteDataStore
    /// Sites with cached files, by name.
    @Published private(set) var entries: [CacheInfo] = []
    @Published private(set) var isLoading = false

    init(dataStore: WKWebsiteDataStore? = nil) {
        self.dataStore = dataStore ?? WKWebsiteDataStore.default()
    }

    /// Works on another profile's store from now on.
    func switchDataStore(_ newDataStore: WKWebsiteDataStore) {
        dataStore = newDataStore
        entries = []
    }

    func loadCacheData() async {
        isLoading = true
        entries = await dataStore.dataRecords(ofTypes: CacheType.all).map(CacheInfo.init)
            .sorted { $0.domain.localizedStandardCompare($1.domain) == .orderedAscending }
        isLoading = false
    }

    /// Records a store holds for the site `host` belongs to (WebKit records are per registrable domain).
    private static func siteRecords(host: String, in store: WKWebsiteDataStore) async -> [WKWebsiteDataRecord] {
        let h = host.lowercased()
        return await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()).filter {
            let name = $0.displayName.lowercased()
            return h == name || h.hasSuffix("." + name)
        }
    }

    /// The domain `clearSiteData` clears for `host`, nil when the store holds nothing for it.
    static func siteDataDomain(host: String, in store: WKWebsiteDataStore) async -> String? {
        await siteRecords(host: host, in: store).map(\.displayName).max { $0.count < $1.count }
    }

    /// Removes everything a store holds for the site `host` belongs to.
    static func clearSiteData(host: String, in store: WKWebsiteDataStore) async {
        let sites = await siteRecords(host: host, in: store).map(\.displayName)
        await remove(WKWebsiteDataStore.allWebsiteDataTypes(), host: host, in: store)
        await ChromiumEngine.shared.forget(sites: Array(Set(sites + [host.lowercased()])))
    }

    private static func remove(_ types: Set<String>, host: String, in store: WKWebsiteDataStore) async {
        let records = await siteRecords(host: host, in: store)
        if !records.isEmpty { await store.removeData(ofTypes: types, for: records) }
    }

    /// The site's cached files, all of them or one kind. Sign-ins stay.
    func clearCache(host: String, only type: CacheType? = nil) async {
        await Self.remove(type.map { [$0.websiteDataType] } ?? CacheType.all, host: host, in: dataStore)
        await loadCacheData()
    }

    /// Caches, databases and storage of one site, its cookies left.
    func clearStoredData(host: String) async {
        await Self.remove(WKWebsiteDataStore.allWebsiteDataTypes().subtracting([WKWebsiteDataTypeCookies]), host: host, in: dataStore)
        await loadCacheData()
    }

    func clear(_ type: CacheType) async {
        await removeEverywhere([type.websiteDataType])
    }

    /// Databases and storage of every site. Sites that keep a sign-in there sign out.
    func clearSiteStorage() async {
        await removeEverywhere([WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeSessionStorage,
                                WKWebsiteDataTypeIndexedDBDatabases, WKWebsiteDataTypeWebSQLDatabases])
    }

    func clearAllCache() async {
        await removeEverywhere(CacheType.all)
        FaviconCache.shared.clear()
    }

    private func removeEverywhere(_ types: Set<String>) async {
        await dataStore.removeData(ofTypes: types, modifiedSince: .distantPast)
        await loadCacheData()
    }

    /// Icons are shared by every profile.
    func clearFaviconCache() {
        FaviconCache.shared.clear()
    }
}
