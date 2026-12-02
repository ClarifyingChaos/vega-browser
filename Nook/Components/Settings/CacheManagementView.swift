// Licensed under GPL-3.0. See LICENSE.
//
//  CacheManagementView.swift
//  Nook
//
//  Created by Jonathan Caudill on 15/08/2025.
//

import SwiftUI
import NookUI

struct CacheManagementView: View {
    @ObservedObject var cacheManager: CacheManager
    @State private var query = ""
    @State private var type: CacheType?
    @State private var byCount = false
    @State private var ascending = true
    @State private var opened: String?

    private var shown: [CacheInfo] {
        let found = cacheManager.entries.filter { entry in
            (query.isEmpty || entry.domain.localizedCaseInsensitiveContains(query)) && (type.map(entry.types.contains) ?? true)
        }
        // The entries come by name already.
        let sorted = byCount ? found.sorted { $0.types.count < $1.types.count } : found
        return ascending ? sorted : sorted.reversed()
    }

    var body: some View {
        let count = cacheManager.entries.count, shown = shown
        SiteDataPage(title: "Cache", summary: count == 1 ? "1 site" : "\(count.formatted()) sites",
                     isLoading: cacheManager.isLoading, isEmpty: shown.isEmpty, query: $query) {
            Button("Clear Disk Cache") { Task { await cacheManager.clear(.disk) } }
            Button("Clear Memory Cache") { Task { await cacheManager.clear(.memory) } }
            Button("Clear Favicon Cache") { cacheManager.clearFaviconCache() }
            VegaMenuDivider()
            Button("Clear All Cache", role: .destructive) { Task { await cacheManager.clearAllCache() } }
        } tools: {
            VegaMenu(type?.rawValue ?? "All") {
                Toggle("All", isOn: picked($type, nil))
                ForEach(CacheType.allCases, id: \.self) { Toggle($0.rawValue, isOn: picked($type, $0)) }
            }
            VegaMenu("Sort") {
                Toggle("Site", isOn: picked($byCount, false))
                Toggle("Kinds kept", isOn: picked($byCount, true))
                VegaMenuDivider()
                Toggle("Ascending", isOn: picked($ascending, true))
                Toggle("Descending", isOn: picked($ascending, false))
            }
        } rows: {
            ForEach(shown) { entry in
                let isOpen = opened == entry.id
                SiteDataRow(site: entry.domain, isOpen: isOpen, name: entry.domain,
                            detail: entry.types.count == 1 ? entry.types[0].rawValue : "\(entry.types.count) kinds",
                            open: { opened = isOpen ? nil : entry.id },
                            clear: { Task { await cacheManager.clearCache(host: entry.domain) } })
                if isOpen {
                    ForEach(entry.types, id: \.self) { type in
                        SiteDataRow(name: type.rawValue, open: {},
                                    clear: { Task { await cacheManager.clearCache(host: entry.domain, only: type) } })
                    }
                }
            }
        }
        .task { await cacheManager.loadCacheData() }
    }
}

/// On when `value` is the one chosen; a menu's toggle for it.
@MainActor func picked<Value: Equatable>(_ choice: Binding<Value>, _ value: Value) -> Binding<Bool> {
    Binding(get: { choice.wrappedValue == value }, set: { _ in choice.wrappedValue = value })
}
