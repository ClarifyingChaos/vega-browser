// Licensed under GPL-3.0. See LICENSE.
//
//  HistorySuggestionItem.swift
//  Nook
//
//  Created by Maciek Bagiński on 18/08/2025.
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

struct HistorySuggestionItem: View {
    let entry: HistoryEntry
    var isSelected: Bool = false
    
    @State private var resolvedFavicon: SwiftUI.Image? = nil

    var body: some View {
        PaletteRow(title: entry.displayTitle, end: entry.url.host(), hint: "Open  \u{21A9}", isSelected: isSelected) {
            (resolvedFavicon ?? Image(systemName: "globe")).resizable().scaledToFit().foregroundStyle(.secondary)
        }
        // Rows are keyed by index, so a row is reused for the next entry as the query changes.
        .task(id: entry.url) {
            resolvedFavicon = nil
            let image = await fetchFavicon(for: entry.url)
            if !Task.isCancelled { resolvedFavicon = image.map(SwiftUI.Image.init(nsImage:)) }
        }
    }

    private func fetchFavicon(for url: URL) async -> NSImage? {
        guard url.scheme == "http" || url.scheme == "https", let cacheKey = FaviconCache.key(for: url) else { return nil }
        // Cache only: a row shown for one keystroke must not start a network fetch.
        return await FaviconCache.shared.cachedImage(for: cacheKey)
    }
}

// MARK: - Colors simplified
