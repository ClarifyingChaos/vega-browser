// Licensed under GPL-3.0. See LICENSE.
//
//  CacheModels.swift
//  Nook
//
//  Created by Jonathan Caudill on 15/08/2025.
//

import Foundation
import WebKit

/// A site with cached files. WebKit tells which kinds a site has, never their size or age.
struct CacheInfo: Identifiable {
    let domain: String
    let types: [CacheType]
    var id: String { domain }

    init(from record: WKWebsiteDataRecord) {
        domain = record.displayName
        types = CacheType.allCases.filter { record.dataTypes.contains($0.websiteDataType) }
    }
}

/// Files a site's page can fetch again. Nothing here signs anyone out: that is in cookies and site storage.
enum CacheType: String, CaseIterable {
    case disk = "Disk cache"
    case memory = "Memory cache"
    case fetch = "Fetch cache"
    case offline = "Offline cache"

    var websiteDataType: String {
        switch self {
        case .disk: WKWebsiteDataTypeDiskCache
        case .memory: WKWebsiteDataTypeMemoryCache
        case .fetch: WKWebsiteDataTypeFetchCache
        case .offline: WKWebsiteDataTypeOfflineWebApplicationCache
        }
    }

    static var all: Set<String> { Set(allCases.map(\.websiteDataType)) }
}
